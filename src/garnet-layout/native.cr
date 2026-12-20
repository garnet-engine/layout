{% if flag?(:wasm32) %}
  # Linked by `garnet/web/build-game` from the Emscripten-compiled `libgarnet-yoga.a`.
{% elsif flag?(:win32) %}
  @[Link(ldflags: "\"#{__DIR__}\\..\\..\\native\\garnet-yoga.lib\"")]
{% elsif flag?(:darwin) %}
  @[Link(ldflags: "#{__DIR__}/../../native/libgarnet-yoga.a")]
  @[Link("c++")]
{% else %}
  @[Link(ldflags: "#{__DIR__}/../../native/libgarnet-yoga.a -lstdc++")]
{% end %}
lib GarnetYoga
  alias Node = Void*

  struct Size
    width : Float32
    height : Float32
  end

  fun config_new = YGConfigNew : Void*
  fun config_free = YGConfigFree(config : Void*)
  fun config_web = YGConfigSetUseWebDefaults(config : Void*, value : Bool)
  fun config_round = YGConfigSetPointScaleFactor(config : Void*, value : Float32)
  fun config_errata = YGConfigSetErrata(config : Void*, value : Int32)
  fun node_new = YGNodeNewWithConfig(config : Void*) : Node
  fun node_free = YGNodeFree(node : Node)
  fun node_reset = YGNodeReset(node : Node)
  fun mark_dirty = YGNodeMarkDirty(node : Node)
  fun remove_child = YGNodeRemoveChild(node : Node, child : Node)
  fun remove_all_children = YGNodeRemoveAllChildren(node : Node)
  fun insert = YGNodeInsertChild(node : Node, child : Node, index : UInt32)
  fun context = YGNodeGetContext(node : Node) : Void*
  fun set_context = YGNodeSetContext(node : Node, value : Void*)
  fun set_measure_handler = garnet_yoga_set_measure_handler(callback : Node, Float32, Int32, Float32, Int32, Float32*, Float32* -> Void)
  fun set_measured = garnet_yoga_set_measured(node : Node, enabled : Int32)
  fun calculate = YGNodeCalculateLayout(node : Node, width : Float32, height : Float32, direction : Int32)
  {% for field in %w(Left Top Width Height) %}
    fun get_{{field.downcase.id}} = {{("YGNodeLayoutGet" + field).id}}(node : Node) : Float32
  {% end %}
  {% for field in %w(Width Height MinWidth MinHeight MaxWidth MaxHeight FlexBasis) %}
    fun set_{{field.underscore.id}} = {{("YGNodeStyleSet" + field).id}}(node : Node, value : Float32)
    fun set_{{field.underscore.id}}_percent = {{("YGNodeStyleSet" + field + "Percent").id}}(node : Node, value : Float32)
  {% end %}
  fun set_width_auto = YGNodeStyleSetWidthAuto(node : Node)
  fun set_height_auto = YGNodeStyleSetHeightAuto(node : Node)
  fun set_flex_basis_auto = YGNodeStyleSetFlexBasisAuto(node : Node)
  fun set_position_auto = YGNodeStyleSetPositionAuto(node : Node, edge : Int32)
  {% for field in %w(Direction FlexDirection AlignItems JustifyContent FlexWrap Overflow PositionType Display) %}
    fun set_{{field.underscore.id}} = {{("YGNodeStyleSet" + field).id}}(node : Node, value : Int32)
  {% end %}
  fun grow = YGNodeStyleSetFlexGrow(node : Node, value : Float32)
  fun shrink = YGNodeStyleSetFlexShrink(node : Node, value : Float32)
  fun gap = YGNodeStyleSetGap(node : Node, gutter : Int32, value : Float32)
  fun padding = YGNodeStyleSetPadding(node : Node, edge : Int32, value : Float32)
  fun margin = YGNodeStyleSetMargin(node : Node, edge : Int32, value : Float32)
  fun margin_percent = YGNodeStyleSetMarginPercent(node : Node, edge : Int32, value : Float32)
  fun margin_auto = YGNodeStyleSetMarginAuto(node : Node, edge : Int32)
  fun border = YGNodeStyleSetBorder(node : Node, edge : Int32, value : Float32)
  fun position = YGNodeStyleSetPosition(node : Node, edge : Int32, value : Float32)
end
