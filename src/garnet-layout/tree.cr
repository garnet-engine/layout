module Garnet::Layout
  # Counters from the last `Tree#calculate` pass for profiling and testing.
  record TreeStats,
    total_nodes : Int32,
    nodes_created : Int32,
    nodes_updated : Int32,
    nodes_reused : Int32,
    nodes_removed : Int32,
    layout_runs : Int32

  # Retained incremental Yoga layout tree keyed by arbitrary node keys `K`.
  #
  # Unlike `Layout.calculate`, which allocates and frees every Yoga node on
  # each call, `Tree` keeps native Yoga nodes alive across frames and only
  # updates styles, child lists, or measure callbacks on nodes that actually
  # changed—letting Yoga skip clean subtrees during layout calculation.
  class Tree(K)
    # Owns only raw native Yoga pointers (no Crystal object references) so
    # finalization can never participate in a Boehm GC cycle with `K`.
    private class NativeArena
      getter config : Void*
      @handles = Set(GarnetYoga::Node).new
      @closed = false

      def initialize
        @config = GarnetYoga.config_new
        GarnetYoga.config_web(@config, true)
        GarnetYoga.config_errata(@config, 0)
      end

      def finalize
        close
      end

      def closed? : Bool
        @closed
      end

      def alloc : GarnetYoga::Node
        handle = GarnetYoga.node_new(@config)
        @handles << handle
        handle
      end

      def free(handle : GarnetYoga::Node) : Nil
        return unless @handles.delete(handle)
        GarnetYoga.remove_all_children(handle)
        GarnetYoga.node_free(handle)
      end

      def close : Nil
        return if @closed
        @handles.each { |handle| GarnetYoga.remove_all_children(handle) }
        @handles.each { |handle| GarnetYoga.node_free(handle) }
        @handles.clear
        GarnetYoga.config_free(@config)
        @closed = true
      end
    end

    private class Entry(K)
      getter handle : GarnetYoga::Node
      property style : Style? = nil
      property children = [] of K
      property parent : K? = nil
      property measure_key : UInt64? = nil
      property measurement : Measurement? = nil
      property? has_measure : Bool = false

      def initialize(@handle : GarnetYoga::Node)
      end
    end

    @arena = NativeArena.new
    @entries = {} of K => Entry(K)
    @pixel_scale : Float32 = -1_f32
    @last_width : Float32 = -1_f32
    @last_height : Float32 = -1_f32
    @last_root : K? = nil
    @dirty = true
    @cached_boxes : Hash(K, Rect)? = nil
    @created = 0
    @updated = 0
    @reused = 0
    @removed = 0
    @layout_runs = 0
    getter last_stats = TreeStats.new(0, 0, 0, 0, 0, 0)

    def closed? : Bool
      @arena.closed?
    end

    def close : Nil
      return if @arena.closed?
      @entries.clear
      @cached_boxes = nil
      @arena.close
    end

    # Begins a frame sync pass, resetting per-frame delta counters.
    def begin_sync : Nil
      raise "Layout::Tree is closed" if @arena.closed?
      @created = 0
      @updated = 0
      @reused = 0
      @removed = 0
    end

    # Returns the retained measure key for *key*, or nil if *key* is unknown or
    # currently has no measure callback. Callers can check this before allocating
    # a measure closure.
    def measure_key?(key : K) : UInt64?
      if entry = @entries[key]?
        entry.measure_key if entry.has_measure?
      end
    end

    # Synchronizes one node's style, child key order, and optional leaf measure
    # callback. Only touches Yoga when style, children, or *measure_key* differ
    # from the previously synced state. When *keep_measure* is true, preserves
    # the node's existing measure callback without requiring a new closure.
    def sync(key : K, style : Style, children : Array(K) = [] of K,
             measure : Proc(Constraints, Size)? = nil, measure_key : UInt64? = nil,
             *, keep_measure : Bool = false) : Nil
      raise "Layout::Tree is closed" if @arena.closed?
      raise ArgumentError.new("Measured nodes must be leaves") if (measure || keep_measure) && !children.empty?
      entry = @entries[key]?
      node_changed = false
      if entry.nil?
        entry = Entry(K).new(@arena.alloc)
        @entries[key] = entry
        @created += 1
        node_changed = true
      end
      if entry.style != style
        style.apply(entry.handle)
        entry.style = style
        node_changed = true
      end
      if entry.children != children
        sync_children(key, entry, children)
        node_changed = true
      end
      if !keep_measure && sync_measure(entry, measure, measure_key)
        node_changed = true
      end
      if node_changed
        @updated += 1
        @dirty = true
      else
        @reused += 1
      end
    end

    # Explicitly marks a leaf measured node dirty so Yoga re-measures it.
    def mark_dirty(key : K) : Nil
      return if @arena.closed?
      if entry = @entries[key]?
        GarnetYoga.mark_dirty(entry.handle) if entry.has_measure?
        @dirty = true
      end
    end

    # Removes any retained nodes not in *live* and frees their native Yoga handles.
    def prune(live : Set(K)) : Int32
      raise "Layout::Tree is closed" if @arena.closed?
      dead : Array(K)? = nil
      @entries.each_key do |key|
        (dead ||= [] of K) << key unless live.includes?(key)
      end
      return 0 unless dead
      dead.each do |key|
        if entry = @entries.delete(key)
          detach_from_parent(key, entry)
          entry.children.each { |child_key| @entries[child_key]?.try(&.parent=(nil)) }
          @arena.free(entry.handle)
        end
      end
      @removed += dead.size
      @dirty = true
      @cached_boxes = nil
      dead.size
    end

    # Re-computes layout for *root* if the tree, viewport, or *pixel_scale* changed
    # since the previous pass, and returns the computed `Rect` per live node.
    def calculate(root : K, width : Float32, height : Float32, *, pixel_scale : Float32 = 0_f32) : Hash(K, Rect)
      calculate_view(root, width, height, pixel_scale: pixel_scale).dup
    end

    # Like `#calculate`, but returns the retained read-only box table without
    # copying. Callers must not mutate the returned hash.
    def calculate_view(root : K, width : Float32, height : Float32, *, pixel_scale : Float32 = 0_f32) : Hash(K, Rect)
      raise "Layout::Tree is closed" if @arena.closed?
      validate_viewport(width, height, pixel_scale)
      root_entry = @entries[root]? || raise KeyError.new("Unknown layout root #{root}")
      update_viewport(root, width, height, pixel_scale)
      boxes = @cached_boxes
      if @dirty || boxes.nil?
        recompute(root_entry, width, height) if @dirty
        boxes = collect_boxes
        @cached_boxes = boxes
      end
      @last_stats = TreeStats.new(@entries.size, @created, @updated, @reused, @removed, @layout_runs)
      boxes
    end

    private def validate_viewport(width : Float32, height : Float32, pixel_scale : Float32) : Nil
      raise ArgumentError.new("Invalid layout viewport") unless {width, height}.all? { |v| v.finite? && v >= 0 }
      raise ArgumentError.new("Invalid layout pixel scale") unless pixel_scale.finite? && pixel_scale >= 0
    end

    private def update_viewport(root : K, width : Float32, height : Float32, pixel_scale : Float32) : Nil
      if @pixel_scale != pixel_scale
        GarnetYoga.config_round(@arena.config, pixel_scale)
        @pixel_scale = pixel_scale
        @dirty = true
      end
      if @last_width != width || @last_height != height || @last_root != root
        @last_width = width
        @last_height = height
        @last_root = root
        @dirty = true
      end
    end

    private def recompute(root_entry : Entry(K), width : Float32, height : Float32) : Nil
      @entries.each_value { |entry| entry.measurement.try(&.error=(nil)) }
      GarnetYoga.calculate(root_entry.handle, width, height, 1)
      @layout_runs += 1
      @dirty = false
      @entries.each_value do |entry|
        if error = entry.measurement.try(&.error)
          raise error
        end
      end
    end

    private def collect_boxes : Hash(K, Rect)
      @entries.to_h do |key, entry|
        handle = entry.handle
        {key, Rect.new(
          finite_or_zero(GarnetYoga.get_left(handle)),
          finite_or_zero(GarnetYoga.get_top(handle)),
          finite_or_zero(GarnetYoga.get_width(handle)),
          finite_or_zero(GarnetYoga.get_height(handle))
        )}
      end
    end

    private def finite_or_zero(value : Float32) : Float32
      value.finite? ? value : 0_f32
    end

    private def sync_children(parent_key : K, entry : Entry(K), children : Array(K)) : Nil
      entry.children.each { |old_child| @entries[old_child]?.try(&.parent=(nil)) }
      GarnetYoga.remove_all_children(entry.handle)
      children.each_with_index do |child_key, index|
        child_entry = @entries[child_key]? || raise KeyError.new("Child layout node must be synced before parent")
        detach_from_parent(child_key, child_entry)
        GarnetYoga.insert(entry.handle, child_entry.handle, index.to_u32)
        child_entry.parent = parent_key
      end
      entry.children = children.dup
    end

    private def detach_from_parent(child_key : K, child_entry : Entry(K)) : Nil
      if old_parent_key = child_entry.parent
        if old_parent = @entries[old_parent_key]?
          GarnetYoga.remove_child(old_parent.handle, child_entry.handle)
          old_parent.children.delete(child_key)
        end
        child_entry.parent = nil
      end
    end

    private def sync_measure(entry : Entry(K), measure : Proc(Constraints, Size)?, measure_key : UInt64?) : Bool
      if measure.nil?
        return false unless entry.has_measure?
        GarnetYoga.measure(entry.handle, Proc(GarnetYoga::Node, Float32, Int32, Float32, Int32, GarnetYoga::Size).new(Pointer(Void).null, Pointer(Void).null))
        GarnetYoga.set_context(entry.handle, Pointer(Void).null)
        entry.measurement = nil
        entry.measure_key = nil
        entry.has_measure = false
        return true
      end
      if entry.has_measure? && measure_key && entry.measure_key == measure_key
        return false
      end
      context = Measurement.new(measure)
      entry.measurement = context
      entry.measure_key = measure_key
      GarnetYoga.set_context(entry.handle, context.box)
      GarnetYoga.measure(entry.handle, ->(handle : GarnetYoga::Node, w : Float32, wm : Int32, h : Float32, hm : Int32) {
        measurement = Box(Measurement).unbox(GarnetYoga.context(handle))
        output = GarnetYoga::Size.new
        begin
          result = measurement.callback.call(Constraints.new(wm == 0 ? nil : w, hm == 0 ? nil : h, wm == 1, hm == 1))
          raise ArgumentError.new("Invalid measurement") unless {result.width, result.height}.all? { |v| v.finite? && v >= 0 }
          output.width = result.width
          output.height = result.height
        rescue ex
          measurement.error = ex
          output.width = output.height = 0_f32
        end
        output
      })
      GarnetYoga.mark_dirty(entry.handle) if entry.has_measure?
      entry.has_measure = true
      true
    end
  end
end
