require "spec"
require "../src/garnet-layout"

alias Flex = Garnet::Layout

it "lays out growable rows and recomputes against resize constraints" do
  first = Flex::Node.new(Flex::Style.new(width: Flex::Length.points(40), height: Flex::Length.points(20)))
  second = Flex::Node.new(Flex::Style.new(grow: 1_f32, height: Flex::Length.points(20)))
  root = Flex::Node.new(Flex::Style.new(direction: :row, padding: 10_f32, gap: 5_f32), [first, second])
  result = Flex.calculate(root, 200_f32, 60_f32)
  result[first].x.should eq(10)
  result[second].x.should eq(55)
  result[second].width.should eq(135)
  Flex.calculate(root, 100_f32, 60_f32)[second].width.should eq(35)
  result[second].width.should eq(135)
end

it "optionally aligns panel geometry to the framebuffer pixel grid" do
  child = Flex::Node.new(Flex::Style.new(width: Flex::Length.points(23.25_f32), height: Flex::Length.points(9.25_f32)))
  root = Flex::Node.new(Flex::Style.new(padding: 0.75_f32), [child])
  fractional = Flex.calculate(root, 80_f32, 40_f32)[child]
  fractional.x.should eq(0.75_f32)
  fractional.width.should eq(23.25_f32)
  aligned = Flex.calculate(root, 80_f32, 40_f32, pixel_scale: 2_f32)[child]
  {aligned.x, aligned.y, aligned.width, aligned.height}.each do |value|
    pixels = value * 2_f32
    pixels.should eq(pixels.round)
  end
end

it "measures leaf content under flex constraints and propagates callback errors safely" do
  leaf = Flex::Node.new(measure: ->(c : Flex::Constraints) { Flex::Size.new({c.width || 80_f32, 80_f32}.min, 24_f32) })
  root = Flex::Node.new(Flex::Style.new(padding: 5_f32), [leaf])
  Flex.calculate(root, 60_f32, 60_f32)[leaf].width.should eq(50)
  Flex.calculate(root, 60_f32, 60_f32)[leaf].height.should eq(24)
  bad = Flex::Node.new(measure: ->(_c : Flex::Constraints) { raise "measurement failed"; Flex::Size.new(0_f32, 0_f32) })
  expect_raises(Exception, "measurement failed") { Flex.calculate(Flex::Node.new(children: [bad]), 50_f32, 50_f32) }
  Flex.calculate(root, 60_f32, 60_f32)[leaf].height.should eq(24)
end

it "measures a scrolling column at the available width without capping text at the viewport height" do
  text = Flex::Node.new(Flex::Style.new(shrink: 0), measure: ->(c : Flex::Constraints) {
    Flex::Size.new(c.width || 200_f32, {c.height || 180_f32, 180_f32}.min)
  })
  card = Flex::Node.new(Flex::Style.new(padding: 4, shrink: 0), [text])
  next_item = Flex::Node.new(Flex::Style.new(height: 20, shrink: 0))
  style = Flex::Style.new(gap: 6, overflow: :scroll)
  root = Flex::Node.new(style, [card, next_item])
  boxes = Flex.calculate(root, 120_f32, 60_f32)
  boxes[root].height.should eq(60)
  boxes[text].width.should eq(112)
  boxes[text].height.should eq(180)
  boxes[card].height.should eq(188)
  boxes[next_item].y.should eq(194)
end

it "rejects shared children and invalid style dimensions" do
  child = Flex::Node.new
  expect_raises(ArgumentError, "multiple parents") { Flex.calculate(Flex::Node.new(children: [child, child]), 50_f32, 50_f32) }
  expect_raises(ArgumentError) { Flex::Style.new(gap: -1_f32) }
end

it "wraps percentage items and applies min constraints, absolute placement and display none" do
  first = Flex::Node.new(Flex::Style.new(width: Flex::Length.percent(60), min_width: Flex::Length.points(65), height: Flex::Length.points(10)))
  second = Flex::Node.new(Flex::Style.new(width: Flex::Length.percent(60), height: Flex::Length.points(10)))
  floating = Flex::Node.new(Flex::Style.new(width: Flex::Length.points(5), height: Flex::Length.points(5), absolute: true, x: 7_f32, y: 9_f32))
  hidden = Flex::Node.new(Flex::Style.new(width: Flex::Length.points(90), height: Flex::Length.points(90), display: false))
  root = Flex::Node.new(Flex::Style.new(direction: :row, wrap: true, gap: 5_f32), [first, second, floating, hidden])
  result = Flex.calculate(root, 100_f32, 60_f32)
  result[first].width.should eq(65)
  result[second].width.should eq(60)
  result[second].y.should be > result[first].y
  result[floating].x.should eq(7)
  result[floating].y.should eq(9)
  result[hidden].width.should eq(0)
end

it "keeps measured contexts alive across collection inside native callbacks" do
  leaf = Flex::Node.new(measure: ->(_constraints : Flex::Constraints) { GC.collect; Flex::Size.new(20_f32, 14_f32) })
  root = Flex::Node.new(children: [leaf])
  5.times { Flex.calculate(root, 100_f32, 100_f32)[leaf].height.should eq(14) }
end

describe "Garnet::Layout::Rect vectors" do
  it "exposes Vec2 views and converts to Math::Rect" do
    rect = Garnet::Layout::Rect.new(10_f32, 20_f32, 30_f32, 40_f32)
    rect.position.should eq(Garnet::Math::Vec2.new(10, 20))
    rect.center.should eq(Garnet::Math::Vec2.new(25, 40))
    rect.contains?(Garnet::Math::Vec2.new(10, 20)).should be_true
    rect.contains?(Garnet::Math::Vec2.new(40, 20)).should be_false
    rect.to_math.width.should eq(30_f32)
  end
end

it "maps every justify mode onto the matching Yoga distribution" do
  box = -> { Flex::Node.new(Flex::Style.new(width: Flex::Length.points(20), height: Flex::Length.points(10))) }
  expected = {
    Flex::Justify::Start        => {0, 20},
    Flex::Justify::Center       => {30, 50},
    Flex::Justify::End          => {60, 80},
    Flex::Justify::SpaceBetween => {0, 80},
    Flex::Justify::SpaceAround  => {15, 65},
    Flex::Justify::SpaceEvenly  => {20, 60},
  }
  expected.each do |justify, (first_x, second_x)|
    first, second = box.call, box.call
    root = Flex::Node.new(Flex::Style.new(direction: :row, justify: justify), [first, second])
    result = Flex.calculate(root, 100_f32, 10_f32)
    {justify, result[first].x, result[second].x}.should eq({justify, first_x, second_x})
  end
end

it "overrides spacing and size while keeping the rest of a style" do
  style = Flex::Style.new(direction: :row, grow: 1, padding: 2, gap: 3, height: 10)
  spaced = style.with_spacing(padding: 6, width: 40)
  {spaced.padding, spaced.gap, spaced.width, spaced.height, spaced.direction, spaced.grow}.should eq(
    {6_f32, 3_f32, Flex::Length.points(40), Flex::Length.points(10), Flex::Direction::Row, 1_f32})
  style.with_spacing.should eq(style)
  expect_raises(ArgumentError) { style.with_spacing(gap: -1) }
end

it "supports CSS-style auto margins uniformly, per axis, and per edge" do
  # margin_x: :auto centers horizontally within available width
  centered_x = Flex::Node.new(Flex::Style.new(width: 60, height: 20, margin_x: :auto))
  root_x = Flex::Node.new(Flex::Style.new(direction: :column), [centered_x])
  res_x = Flex.calculate(root_x, 200_f32, 100_f32)
  res_x[centered_x].x.should eq(70_f32)
  res_x[centered_x].y.should eq(0_f32)

  # margin: :auto centers along both axes
  centered_both = Flex::Node.new(Flex::Style.new(width: 60, height: 20, margin: :auto))
  root_both = Flex::Node.new(Flex::Style.new(direction: :column), [centered_both])
  res_both = Flex.calculate(root_both, 200_f32, 100_f32)
  res_both[centered_both].x.should eq(70_f32)
  res_both[centered_both].y.should eq(40_f32)

  # margin_left: :auto pushes a row item to the trailing edge
  left = Flex::Node.new(Flex::Style.new(width: 30, height: 20))
  right = Flex::Node.new(Flex::Style.new(width: 40, height: 20, margin_left: :auto))
  row = Flex::Node.new(Flex::Style.new(direction: :row), [left, right])
  res_row = Flex.calculate(row, 200_f32, 40_f32)
  res_row[left].x.should eq(0_f32)
  res_row[right].x.should eq(160_f32)
end

it "overrides individual padding edges while retaining the other insets" do
  style = Flex::Style.new(padding: 6, padding_left: 12, padding_bottom: 4)
  child = Flex::Node.new(Flex::Style.new(grow: 1))
  root = Flex::Node.new(style.with_spacing(padding_top: 0), [child])
  box = Flex.calculate(root, 100_f32, 50_f32)[child]
  {box.x, box.y, box.width, box.height}.should eq({12, 0, 82, 46})
  style.padding_top.should be_nil
  expect_raises(ArgumentError) { style.with_spacing(padding_right: -1) }
  expect_raises(ArgumentError) { Flex::Style.new(padding_left: Float32::NAN) }
end

it "mirrors flex rows and column alignment while keeping absolute offsets physical" do
  item = Flex::Node.new(Flex::Style.new(width: 24, height: 10))
  badge = Flex::Node.new(Flex::Style.new(absolute: true, x: 3, y: 4, width: 8, height: 8))
  row = Flex::Node.new(Flex::Style.new(direction: :row, width: 80), [item, badge])
  root = Flex::Node.new(Flex::Style.new(align: :start), [row])

  left = Flex.calculate(root, 200_f32, 60_f32)
  right = Flex.calculate(root, 200_f32, 60_f32, writing_direction: :rtl)
  left[row].x.should eq(0)
  left[item].x.should eq(0)
  right[row].x.should eq(120)
  right[item].x.should eq(56)
  right[badge].should eq(Flex::Rect.new(3, 4, 8, 8))
end

it "resolves logical edges before physical defaults and composes with row reverse" do
  first = Flex::Node.new(Flex::Style.new(width: 20, margin_start: 3, margin_end: 5))
  style = Flex::Style.new(direction: :row, padding_left: 1, padding_right: 2, padding_start: 10)
  root = Flex::Node.new(style, [first])
  Flex.calculate(root, 100_f32, 30_f32)[first].x.should eq(13)
  Flex.calculate(root, 100_f32, 30_f32, writing_direction: :rtl)[first].x.should eq(67)
  reversed = Flex::Node.new(style.with_direction(:row_reverse).with_spacing(padding_end: 7), [first])
  Flex.calculate(reversed, 100_f32, 30_f32, writing_direction: :rtl)[first].x.should eq(12)
  expect_raises(ArgumentError) { Flex::Style.new(padding_start: -1) }
  expect_raises(ArgumentError) { style.with_spacing(padding_end: Float32::NAN) }
end

it "starts each wrapped line on the right and preserves physical padding" do
  style = Flex::Style.new(width: 50, height: 12, margin_start: Flex::Margin.percent(10))
  first = Flex::Node.new(style)
  second = Flex::Node.new(style)
  root = Flex::Node.new(Flex::Style.new(direction: :row, wrap: true, padding_left: 4, padding_right: 16), [first, second])
  rtl = Flex.calculate(root, 120_f32, 24_f32, writing_direction: :rtl)
  # 100 units of content width, 10 units of leading margin on each line.
  rtl[first].should eq(Flex::Rect.new(44, 0, 50, 12))
  rtl[second].should eq(Flex::Rect.new(44, 12, 50, 12))
  Flex.calculate(root, 120_f32, 24_f32)[first].x.should eq(14)
end
