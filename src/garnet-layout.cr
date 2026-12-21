require "set"
require "garnet-math/vec"
require "garnet-math/rect"
require "./garnet-layout/native"
require "./garnet-layout/tree"

module Garnet::Layout
  # Matches YGDirection. A nil style override inherits from the parent.
  enum WritingDirection
    LTR = 1
    RTL = 2
  end

  enum Direction
    Column
    ColumnReverse
    Row
    RowReverse
  end
  enum Align
    Auto
    Start
    Center
    End
    Stretch
  end
  # Matches the vendored YGOverflow values. Clipping and scroll offsets
  # belong to the renderer. Scroll changes the main-axis measurement.
  enum Overflow
    Visible
    Hidden
    Scroll
  end
  enum Justify
    Start
    Center
    End
    SpaceBetween
    SpaceAround
    SpaceEvenly

    # The vendored Yoga's `YGJustify` value, whose enum starts with `Auto`.
    def yoga : Int32
      case self
      in .start?         then 1
      in .center?        then 2
      in .end?           then 3
      in .space_between? then 4
      in .space_around?  then 5
      in .space_evenly?  then 6
      end
    end
  end
  # A measured size in layout units.
  record Size, width : Float32, height : Float32 do
    # Returns `{width, height}` as a vector.
    def to_vec2 : Garnet::Math::Vec2
      Garnet::Math::Vec2.new(width, height)
    end
  end

  # A laid-out box: *x*/*y* are the top-left corner (Y down), in layout units.
  #
  # Layout keeps this immutable Y-down record rather than `Garnet::Math::Rect`
  # (whose `top`/`bottom` follow Y-up). `#to_math` converts when needed.
  record Rect, x : Float32, y : Float32, width : Float32, height : Float32 do
    # Top-left corner.
    def position : Garnet::Math::Vec2
      Garnet::Math::Vec2.new(x, y)
    end

    # Width and height as a vector.
    def extent : Garnet::Math::Vec2
      Garnet::Math::Vec2.new(width, height)
    end

    # Center point.
    def center : Garnet::Math::Vec2
      Garnet::Math::Vec2.new(x + width / 2, y + height / 2)
    end

    # Reports whether *point* lies inside, including the top and left edges.
    def contains?(point : Garnet::Math::Vec2) : Bool
      x <= point.x < x + width && y <= point.y < y + height
    end

    # Converts to a `Garnet::Math::Rect` with the same fields.
    def to_math : Garnet::Math::Rect
      Garnet::Math::Rect.new(x, y, width, height)
    end
  end
  record Constraints, width : Float32?, height : Float32?, width_exact : Bool, height_exact : Bool

  struct Length
    getter value : Float32
    getter? percent : Bool

    def initialize(value : Number, @percent = false)
      @value = value.to_f32
      raise ArgumentError.new("Layout lengths must be finite and nonnegative") unless @value.finite? && @value >= 0
    end

    def self.points(value : Number) : self
      new(value.to_f32)
    end

    def self.percent(value : Number) : self
      new(value.to_f32, true)
    end
  end

  # Margin value for a layout edge: points, percent, or `auto` (absorbing
  # remaining free space along an axis, matching CSS `margin: auto`).
  struct Margin
    enum Unit
      Points
      Percent
      Auto
    end

    getter value : Float32
    getter unit : Unit

    AUTO = new(0_f32, Unit::Auto)

    def initialize(value : Number = 0_f32, @unit : Unit = Unit::Points)
      @value = value.to_f32
      unless @unit.auto? || @value.finite?
        raise ArgumentError.new("Layout margins must be finite")
      end
    end

    def self.points(value : Number) : self
      new(value.to_f32, Unit::Points)
    end

    def self.percent(value : Number) : self
      new(value.to_f32, Unit::Percent)
    end

    def self.auto : self
      AUTO
    end

    def auto? : Bool
      @unit.auto?
    end

    def percent? : Bool
      @unit.percent?
    end
  end

  struct Style
    getter width : Length?, height : Length?, min_width : Length?, min_height : Length?, max_width : Length?, max_height : Length?, basis : Length?
    getter direction : Direction, align : Align, justify : Justify, overflow : Overflow
    getter grow : Float32, shrink : Float32, gap : Float32, padding : Float32, border : Float32, x : Float32, y : Float32
    getter padding_left : Float32?, padding_top : Float32?, padding_right : Float32?, padding_bottom : Float32?
    getter writing_direction : WritingDirection?
    getter padding_start : Float32?, padding_end : Float32?
    getter margin_start : Margin?, margin_end : Margin?
    getter margin_left : Margin, margin_top : Margin, margin_right : Margin, margin_bottom : Margin
    getter? wrap : Bool, absolute : Bool, display : Bool, pin_right : Bool, pin_bottom : Bool

    def margin : Margin
      @margin_left
    end

    # Lengths take a `Length` or any number of points (`width: 140` is
    # `Length.points(140)`); margins accept a number, `Margin`, or `:auto`
    # uniformly (`margin: :auto`), per axis (`margin_x: :auto`, `margin_y: :auto`),
    # or per edge (`margin_left: :auto`, etc.).
    def initialize(width : Length | Number | Nil = nil, height : Length | Number | Nil = nil,
                   min_width : Length | Number | Nil = nil, min_height : Length | Number | Nil = nil,
                   max_width : Length | Number | Nil = nil, max_height : Length | Number | Nil = nil,
                   basis : Length | Number | Nil = nil,
                   @direction : Direction = Direction::Column, @align : Align = Align::Stretch, @justify : Justify = Justify::Start,
                   grow : Number = 0, shrink : Number = 1, gap : Number = 0, padding : Number = 0,
                   padding_left : Number? = nil, padding_top : Number? = nil,
                   padding_right : Number? = nil, padding_bottom : Number? = nil,
                   margin : Margin | Number | Symbol = 0,
                   margin_x : Margin | Number | Symbol | Nil = nil, margin_y : Margin | Number | Symbol | Nil = nil,
                   margin_left : Margin | Number | Symbol | Nil = nil, margin_top : Margin | Number | Symbol | Nil = nil,
                   margin_right : Margin | Number | Symbol | Nil = nil, margin_bottom : Margin | Number | Symbol | Nil = nil,
                   border : Number = 0, x : Number = 0, y : Number = 0, @wrap : Bool = false, @absolute : Bool = false,
                   @display : Bool = true, @overflow : Overflow = Overflow::Visible,
                   @writing_direction : WritingDirection? = nil,
                   padding_start : Number? = nil, padding_end : Number? = nil,
                   margin_start : Margin | Number | Symbol | Nil = nil,
                   margin_end : Margin | Number | Symbol | Nil = nil,
                   @pin_right : Bool = false, @pin_bottom : Bool = false)
      @width, @height = Style.length(width), Style.length(height)
      @min_width, @min_height = Style.length(min_width), Style.length(min_height)
      @max_width, @max_height = Style.length(max_width), Style.length(max_height)
      @basis = Style.length(basis)
      @grow, @shrink, @gap = grow.to_f32, shrink.to_f32, gap.to_f32
      @padding, @border = padding.to_f32, border.to_f32
      @padding_left = padding_left.try(&.to_f32)
      @padding_top = padding_top.try(&.to_f32)
      @padding_right = padding_right.try(&.to_f32)
      @padding_bottom = padding_bottom.try(&.to_f32)
      @padding_start = padding_start.try(&.to_f32)
      @padding_end = padding_end.try(&.to_f32)
      @margin_start = margin_start.try { |value| Style.parse_margin(value) }
      @margin_end = margin_end.try { |value| Style.parse_margin(value) }
      base_margin = Style.parse_margin(margin)
      mx = margin_x ? Style.parse_margin(margin_x) : base_margin
      my = margin_y ? Style.parse_margin(margin_y) : base_margin
      @margin_left = margin_left ? Style.parse_margin(margin_left) : mx
      @margin_right = margin_right ? Style.parse_margin(margin_right) : mx
      @margin_top = margin_top ? Style.parse_margin(margin_top) : my
      @margin_bottom = margin_bottom ? Style.parse_margin(margin_bottom) : my
      @x, @y = x.to_f32, y.to_f32
      raise ArgumentError.new("Invalid layout spacing/flex") unless {@grow, @shrink, @gap, @padding, @border}.all? { |v| v.finite? && v >= 0 } &&
                                                                    {@padding_left, @padding_top, @padding_right, @padding_bottom, @padding_start, @padding_end}.all? { |v| v.nil? || (v.finite? && v >= 0) } &&
                                                                    @x.finite? && @y.finite?
      raise ArgumentError.new("Auto item alignment unsupported") if align.auto?
    end

    protected def self.length(value : Length | Number | Nil) : Length?
      value.is_a?(Number) ? Length.points(value) : value
    end

    protected def self.parse_margin(value : Margin | Number | Symbol) : Margin
      case value
      when Margin
        value
      when Number
        Margin.points(value)
      when Symbol
        raise ArgumentError.new("Unsupported margin symbol :#{value}; expected :auto") unless value == :auto
        Margin::AUTO
      else
        raise ArgumentError.new("Unsupported margin value")
      end
    end

    def with_display(enabled : Bool) : self
      result = self
      result.display = enabled
      result
    end

    def with_position(x : Number = self.x, y : Number = self.y) : self
      x, y = x.to_f32, y.to_f32
      raise ArgumentError.new("Invalid layout position") unless x.finite? && y.finite?
      result = self
      result.x = x
      result.y = y
      result
    end

    def with_height(height : Length | Number | Nil) : self
      result = self
      result.height = Style.length(height)
      result
    end

    def with_min_width(min_width : Length | Number | Nil) : self
      result = self
      result.min_width = Style.length(min_width)
      result
    end

    def with_min_height(min_height : Length | Number | Nil) : self
      result = self
      result.min_height = Style.length(min_height)
      result
    end

    def with_direction(direction : Direction) : self
      result = self
      result.direction = direction
      result
    end

    def with_writing_direction(value : WritingDirection?) : self
      result = self
      result.writing_direction = value
      result
    end

    def with_overflow(overflow : Overflow) : self
      result = self
      result.overflow = overflow
      result
    end

    def with_grow(grow : Number) : self
      grow = grow.to_f32
      raise ArgumentError.new("Invalid flex grow") unless grow.finite? && grow >= 0
      result = self
      result.grow = grow
      result
    end

    # A copy with the given spacing and size in place of these; nil keeps
    # the current value. Lets styling override them without restating the
    # rest of the layout.
    def with_spacing(*, padding : Number? = nil,
                     padding_left : Number? = nil, padding_top : Number? = nil,
                     padding_right : Number? = nil, padding_bottom : Number? = nil,
                     padding_start : Number? = nil, padding_end : Number? = nil,
                     gap : Number? = nil,
                     width : Length | Number | Nil = nil, height : Length | Number | Nil = nil) : self
      result = self
      if padding
        raise ArgumentError.new("Invalid layout padding") unless padding.to_f32.finite? && padding >= 0
        result.padding = padding.to_f32
      end
      if padding_left
        raise ArgumentError.new("Invalid layout padding") unless padding_left.to_f32.finite? && padding_left >= 0
        result.padding_left = padding_left.to_f32
      end
      if padding_top
        raise ArgumentError.new("Invalid layout padding") unless padding_top.to_f32.finite? && padding_top >= 0
        result.padding_top = padding_top.to_f32
      end
      if padding_right
        raise ArgumentError.new("Invalid layout padding") unless padding_right.to_f32.finite? && padding_right >= 0
        result.padding_right = padding_right.to_f32
      end
      if padding_bottom
        raise ArgumentError.new("Invalid layout padding") unless padding_bottom.to_f32.finite? && padding_bottom >= 0
        result.padding_bottom = padding_bottom.to_f32
      end
      if padding_start
        raise ArgumentError.new("Invalid layout padding") unless padding_start.to_f32.finite? && padding_start >= 0
        result.padding_start = padding_start.to_f32
      end
      if padding_end
        raise ArgumentError.new("Invalid layout padding") unless padding_end.to_f32.finite? && padding_end >= 0
        result.padding_end = padding_end.to_f32
      end
      if gap
        raise ArgumentError.new("Invalid layout gap") unless gap.to_f32.finite? && gap >= 0
        result.gap = gap.to_f32
      end
      width.try { |value| result.width = Style.length(value) }
      height.try { |value| result.height = Style.length(value) }
      result
    end

    def as_absolute : self
      result = self
      result.absolute = true
      result
    end

    protected setter absolute : Bool, display : Bool, x : Float32, y : Float32, direction : Direction, grow : Float32, height : Length?
    protected setter padding : Float32, gap : Float32, width : Length?, min_width : Length?, min_height : Length?
    protected setter padding_left : Float32?, padding_top : Float32?, padding_right : Float32?, padding_bottom : Float32?
    protected setter overflow : Overflow
    protected setter padding_start : Float32?, padding_end : Float32?, writing_direction : WritingDirection?

    protected def apply(node : GarnetYoga::Node)
      apply_length(node, @width, ->(n : GarnetYoga::Node, v : Float32) { GarnetYoga.set_width(n, v) },
        ->(n : GarnetYoga::Node, v : Float32) { GarnetYoga.set_width_percent(n, v) },
        ->(n : GarnetYoga::Node) { GarnetYoga.set_width_auto(n) })
      apply_length(node, @height, ->(n : GarnetYoga::Node, v : Float32) { GarnetYoga.set_height(n, v) },
        ->(n : GarnetYoga::Node, v : Float32) { GarnetYoga.set_height_percent(n, v) },
        ->(n : GarnetYoga::Node) { GarnetYoga.set_height_auto(n) })
      apply_length(node, @basis, ->(n : GarnetYoga::Node, v : Float32) { GarnetYoga.set_flex_basis(n, v) },
        ->(n : GarnetYoga::Node, v : Float32) { GarnetYoga.set_flex_basis_percent(n, v) },
        ->(n : GarnetYoga::Node) { GarnetYoga.set_flex_basis_auto(n) })
      apply_opt_length(node, @min_width, ->(n : GarnetYoga::Node, v : Float32) { GarnetYoga.set_min_width(n, v) },
        ->(n : GarnetYoga::Node, v : Float32) { GarnetYoga.set_min_width_percent(n, v) })
      apply_opt_length(node, @min_height, ->(n : GarnetYoga::Node, v : Float32) { GarnetYoga.set_min_height(n, v) },
        ->(n : GarnetYoga::Node, v : Float32) { GarnetYoga.set_min_height_percent(n, v) })
      apply_opt_length(node, @max_width, ->(n : GarnetYoga::Node, v : Float32) { GarnetYoga.set_max_width(n, v) },
        ->(n : GarnetYoga::Node, v : Float32) { GarnetYoga.set_max_width_percent(n, v) })
      apply_opt_length(node, @max_height, ->(n : GarnetYoga::Node, v : Float32) { GarnetYoga.set_max_height(n, v) },
        ->(n : GarnetYoga::Node, v : Float32) { GarnetYoga.set_max_height_percent(n, v) })
      GarnetYoga.set_direction(node, @writing_direction.try(&.value) || 0)
      GarnetYoga.set_flex_direction(node, direction.value)
      GarnetYoga.set_align_items(node, align.value)
      GarnetYoga.set_justify_content(node, justify.yoga)
      GarnetYoga.set_flex_wrap(node, wrap? ? 1 : 0)
      GarnetYoga.set_overflow(node, overflow.value)
      GarnetYoga.set_position_type(node, absolute? ? 2 : 1)
      GarnetYoga.set_display(node, display? ? 0 : 1)
      GarnetYoga.grow(node, grow)
      GarnetYoga.shrink(node, shrink)
      GarnetYoga.gap(node, 2, gap)
      GarnetYoga.padding(node, 0, @padding_left || padding)
      GarnetYoga.padding(node, 1, @padding_top || padding)
      GarnetYoga.padding(node, 2, @padding_right || padding)
      GarnetYoga.padding(node, 3, @padding_bottom || padding)
      apply_margin(node, 0, @margin_left)
      apply_margin(node, 1, @margin_top)
      apply_margin(node, 2, @margin_right)
      apply_margin(node, 3, @margin_bottom)
      # Reset omitted logical edges on retained nodes so physical edges
      # take effect again when an override is removed.
      GarnetYoga.padding(node, 4, @padding_start || Float32::NAN)
      GarnetYoga.padding(node, 5, @padding_end || Float32::NAN)
      apply_margin(node, 4, @margin_start)
      apply_margin(node, 5, @margin_end)
      GarnetYoga.border(node, 8, border)
      # Retained nodes must forget a previously pinned edge on each axis.
      apply_axis(node, 0, 2, x, pin_right?)
      apply_axis(node, 1, 3, y, pin_bottom?)
    end

    private def apply_axis(node, first, last, offset, reverse)
      near, far = reverse ? {last, first} : {first, last}
      GarnetYoga.set_position_auto(node, far)
      absolute? ? GarnetYoga.position(node, near, offset) : GarnetYoga.set_position_auto(node, near)
    end

    private def apply_length(node : GarnetYoga::Node, value : Length?,
                             set_points : Proc(GarnetYoga::Node, Float32, Nil),
                             set_percent : Proc(GarnetYoga::Node, Float32, Nil),
                             set_auto : Proc(GarnetYoga::Node, Nil)) : Nil
      if value
        value.percent? ? set_percent.call(node, value.value) : set_points.call(node, value.value)
      else
        set_auto.call(node)
      end
    end

    private def apply_opt_length(node : GarnetYoga::Node, value : Length?,
                                 set_points : Proc(GarnetYoga::Node, Float32, Nil),
                                 set_percent : Proc(GarnetYoga::Node, Float32, Nil)) : Nil
      if value
        value.percent? ? set_percent.call(node, value.value) : set_points.call(node, value.value)
      else
        set_points.call(node, Float32::NAN)
      end
    end

    private def apply_margin(node : GarnetYoga::Node, edge : Int32, margin : Margin?) : Nil
      return GarnetYoga.margin(node, edge, Float32::NAN) unless margin
      case margin.unit
      in .points?  then GarnetYoga.margin(node, edge, margin.value)
      in .percent? then GarnetYoga.margin_percent(node, edge, margin.value)
      in .auto?    then GarnetYoga.margin_auto(node, edge)
      end
    end
  end

  class Node
    getter style : Style
    getter measure : Proc(Constraints, Size)?
    @children : Array(Node)

    def initialize(@style = Style.new, children : Enumerable(Node) = [] of Node, @measure = nil)
      @children = children.to_a.dup
      raise ArgumentError.new("Measured nodes must be leaves") if measure && !@children.empty?
    end

    def children : Array(Node)
      @children.dup
    end
  end

  class Result
    def initialize(@boxes : Hash(Node, Rect))
    end

    def [](node : Node) : Rect
      @boxes[node]
    end
  end

  private class Measurement
    getter callback : Proc(Constraints, Size)
    property error : Exception?
    getter box : Void* = Pointer(Void).null

    def initialize(@callback)
      @box = Box.box(self)
    end

    @@installed = false

    def self.ensure_handler : Nil
      return if @@installed
      @@installed = true
      GarnetYoga.set_measure_handler(->(handle : GarnetYoga::Node, w : Float32, wm : Int32, h : Float32, hm : Int32, out_w : Float32*, out_h : Float32*) {
        measurement = Box(Measurement).unbox(GarnetYoga.context(handle))
        begin
          result = measurement.callback.call(Constraints.new(wm == 0 ? nil : w, hm == 0 ? nil : h, wm == 1, hm == 1))
          raise ArgumentError.new("Invalid measurement") unless {result.width, result.height}.all? { |v| v.finite? && v >= 0 }
          out_w.value = result.width
          out_h.value = result.height
        rescue ex
          measurement.error = ex
          out_w.value = 0_f32
          out_h.value = 0_f32
        end
        nil
      })
    end
  end

  # A positive pixel scale aligns layout positions and sizes to the output grid.
  # Zero preserves fractional geometry.
  def self.calculate(root : Node, width : Float32, height : Float32, *, pixel_scale = 0_f32, writing_direction : WritingDirection = WritingDirection::LTR) : Result
    raise ArgumentError.new("Invalid layout viewport") unless {width, height}.all? { |v| v.finite? && v >= 0 }
    raise ArgumentError.new("Invalid layout pixel scale") unless pixel_scale.finite? && pixel_scale >= 0
    nodes = {} of Node => GarnetYoga::Node
    measurements = [] of Measurement
    config = GarnetYoga.config_new
    begin
      GarnetYoga.config_web(config, true)
      GarnetYoga.config_round(config, pixel_scale)
      GarnetYoga.config_errata(config, 0)
      build = uninitialized Proc(Node, Int32, GarnetYoga::Node)
      build = ->(node : Node, depth : Int32) do
        raise ArgumentError.new("Layout depth/node limit exceeded") if depth > 64 || nodes.size >= 10_000
        raise ArgumentError.new("Layout cycle or multiple parents") if nodes.has_key?(node)
        native = GarnetYoga.node_new(config)
        nodes[node] = native
        node.style.apply(native)
        if callback = node.measure
          Measurement.ensure_handler
          context = Measurement.new(callback)
          measurements << context
          GarnetYoga.set_context(native, context.box)
          GarnetYoga.set_measured(native, 1)
        end
        node.children.each_with_index { |child, index| GarnetYoga.insert(native, build.call(child, depth + 1), index.to_u32) }
        native
      end
      native = build.call(root, 0)
      GarnetYoga.calculate(native, width, height, writing_direction.value)
      measurements.each do |context|
        if error = context.error
          raise error
        end
      end
      boxes = nodes.to_h { |node, handle| {node, Rect.new(GarnetYoga.get_left(handle), GarnetYoga.get_top(handle), GarnetYoga.get_width(handle), GarnetYoga.get_height(handle))} }
      Result.new(boxes)
    ensure
      nodes.values.reverse_each { |node| GarnetYoga.node_free(node) }
      GarnetYoga.config_free(config)
    end
  end
end
