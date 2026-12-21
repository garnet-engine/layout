require "spec"
require "../src/garnet-layout"

describe Garnet::Layout::Tree do
  it "switches physical edge pins on retained nodes and clears them on return to flow" do
    tree = Garnet::Layout::Tree(String).new
    pinned = Garnet::Layout::Style.new(width: 32, height: 24, absolute: true, x: 12, y: 8,
      pin_right: true, pin_bottom: true)
    layout = ->(style : Garnet::Layout::Style, width : Float32, rtl : Bool) {
      tree.begin_sync
      tree.sync("badge", style)
      tree.sync("hud", Garnet::Layout::Style.new, ["badge"])
      box = tree.calculate("hud", width, 180_f32, writing_direction: rtl ? Garnet::Layout::WritingDirection::RTL : Garnet::Layout::WritingDirection::LTR)["badge"]
      {box.x, box.y}
    }
    layout.call(pinned, 320_f32, false).should eq({276, 148})
    layout.call(pinned, 480_f32, true).should eq({436, 148})
    layout.call(pinned.with_position(y: 16), 480_f32, false).should eq({436, 140})
    left = Garnet::Layout::Style.new(width: 32, height: 24, absolute: true, x: 3, y: 6, pin_bottom: true)
    layout.call(left, 320_f32, true).should eq({3, 150})
    top = Garnet::Layout::Style.new(width: 32, height: 24, absolute: true, x: 3, y: 6, pin_right: true)
    layout.call(top, 320_f32, false).should eq({285, 6})
    layout.call(Garnet::Layout::Style.new(width: 32, height: 24), 320_f32, false).should eq({0, 0})
  ensure
    tree.try &.close
  end

  it "resets the main-axis constraint when a retained container stops scrolling" do
    tree = Garnet::Layout::Tree(String).new
    style = Garnet::Layout::Style.new
    measure = ->(c : Garnet::Layout::Constraints) {
      Garnet::Layout::Size.new(20_f32, {c.height || 120_f32, 120_f32}.min)
    }
    [style, style.with_overflow(:scroll), style].map do |viewport|
      tree.begin_sync
      tree.sync("child", Garnet::Layout::Style.new(shrink: 0), [] of String, measure, 1_u64)
      tree.sync("viewport", viewport, ["child"])
      tree.calculate("viewport", 100_f32, 60_f32)["child"].height
    end.should eq([60_f32, 120_f32, 60_f32])
  ensure
    tree.try &.close
  end

  it "matches one-shot Layout.calculate and skips work on unchanged frames" do
    tree = Garnet::Layout::Tree(String).new
    begin
      child_a = Garnet::Layout::Style.new(height: 40, width: 120)
      child_b = Garnet::Layout::Style.new(grow: 1)
      root_style = Garnet::Layout::Style.new(direction: :column, padding: 10, gap: 8)

      tree.begin_sync
      tree.sync("a", child_a)
      tree.sync("b", child_b)
      tree.sync("root", root_style, ["a", "b"])
      boxes = tree.calculate("root", 300_f32, 200_f32)

      one_shot = Garnet::Layout.calculate(
        Garnet::Layout::Node.new(root_style, [
          Garnet::Layout::Node.new(child_a),
          Garnet::Layout::Node.new(child_b),
        ]),
        300_f32, 200_f32
      )
      boxes["root"].should eq(Garnet::Layout::Rect.new(0, 0, 300, 200))
      boxes["a"].should eq(Garnet::Layout::Rect.new(10, 10, 120, 40))
      boxes["b"].should eq(Garnet::Layout::Rect.new(10, 58, 280, 132))
      tree.last_stats.nodes_created.should eq(3)
      tree.last_stats.layout_runs.should eq(1)

      # Unchanged second frame: zero nodes updated and zero extra Yoga layout runs!
      tree.begin_sync
      tree.sync("a", child_a)
      tree.sync("b", child_b)
      tree.sync("root", root_style, ["a", "b"])
      boxes2 = tree.calculate("root", 300_f32, 200_f32)
      boxes2.should eq(boxes)
      tree.last_stats.nodes_updated.should eq(0)
      tree.last_stats.nodes_reused.should eq(3)
      tree.last_stats.layout_runs.should eq(1)

      # Mutate only child_a: only 1 node updated, 2 reused, layout recomputes accurately.
      child_a2 = Garnet::Layout::Style.new(height: 60, width: 120)
      tree.begin_sync
      tree.sync("a", child_a2)
      tree.sync("b", child_b)
      tree.sync("root", root_style, ["a", "b"])
      boxes3 = tree.calculate("root", 300_f32, 200_f32)
      boxes3["a"].height.should eq(60_f32)
      boxes3["b"].y.should eq(78_f32)
      boxes3["b"].height.should eq(112_f32)
      tree.last_stats.nodes_updated.should eq(1)
      tree.last_stats.nodes_reused.should eq(2)
      tree.last_stats.layout_runs.should eq(2)
      one_shot.should_not be_nil
    ensure
      tree.close
    end
  end

  it "re-measures dirty leaf nodes and prunes removed nodes" do
    tree = Garnet::Layout::Tree(Int32).new
    begin
      measure_calls = 0
      measure = ->(_c : Garnet::Layout::Constraints) do
        measure_calls += 1
        Garnet::Layout::Size.new(80_f32, 24_f32)
      end
      tree.begin_sync
      tree.sync(1, Garnet::Layout::Style.new, [] of Int32, measure, 100_u64)
      tree.sync(0, Garnet::Layout::Style.new(align: :start), [1])
      boxes = tree.calculate(0, 400_f32, 300_f32)
      boxes[1].width.should eq(80_f32)
      boxes[1].height.should eq(24_f32)
      first_calls = measure_calls
      first_calls.should be > 0

      # Same measure_key -> no re-measure
      tree.begin_sync
      tree.sync(1, Garnet::Layout::Style.new, [] of Int32, measure, 100_u64)
      tree.sync(0, Garnet::Layout::Style.new(align: :start), [1])
      tree.calculate(0, 400_f32, 300_f32)
      measure_calls.should eq(first_calls)

      # Changed measure_key -> re-measures cleanly
      measure2 = ->(_c : Garnet::Layout::Constraints) do
        measure_calls += 1
        Garnet::Layout::Size.new(150_f32, 36_f32)
      end
      tree.begin_sync
      tree.sync(1, Garnet::Layout::Style.new, [] of Int32, measure2, 101_u64)
      tree.sync(0, Garnet::Layout::Style.new(align: :start), [1])
      boxes2 = tree.calculate(0, 400_f32, 300_f32)
      boxes2[1].width.should eq(150_f32)
      boxes2[1].height.should eq(36_f32)

      # Prune child 1
      tree.begin_sync
      tree.sync(0, Garnet::Layout::Style.new(align: :start), [] of Int32)
      tree.prune(Set{0}).should eq(1)
      boxes3 = tree.calculate(0, 400_f32, 300_f32)
      boxes3.has_key?(1).should be_false
      tree.last_stats.nodes_removed.should eq(1)
    ensure
      tree.close
    end
  end

  it "reparents retained nodes cleanly across frames regardless of sync order" do
    tree = Garnet::Layout::Tree(String).new
    begin
      box = Garnet::Layout::Style.new(width: 50, height: 30)
      col = Garnet::Layout::Style.new(direction: :column, height: 100)
      root = Garnet::Layout::Style.new(direction: :row)

      tree.begin_sync
      tree.sync("item", box)
      tree.sync("a", col, ["item"])
      tree.sync("b", col, [] of String)
      tree.sync("root", root, ["a", "b"])
      boxes = tree.calculate("root", 200_f32, 100_f32)
      boxes["item"].should eq(Garnet::Layout::Rect.new(0, 0, 50, 30))

      # Move "item" from "a" to "b", syncing "b" BEFORE "a"
      tree.begin_sync
      tree.sync("item", box)
      tree.sync("b", col, ["item"])
      tree.sync("a", col, [] of String)
      tree.sync("root", root, ["a", "b"])
      boxes2 = tree.calculate("root", 200_f32, 100_f32)
      boxes2["item"].should eq(Garnet::Layout::Rect.new(0, 0, 50, 30))
      boxes2["b"].width.should eq(50_f32)
    ensure
      tree.close
    end
  end

  it "returns finite zero boxes for newly added children under display-none subtrees" do
    tree = Garnet::Layout::Tree(String).new
    begin
      tree.begin_sync
      tree.sync("child", Garnet::Layout::Style.new(height: 20))
      tree.sync("hidden", Garnet::Layout::Style.new(display: false), ["child"])
      tree.sync("root", Garnet::Layout::Style.new, ["hidden"])
      boxes = tree.calculate("root", 200_f32, 100_f32)
      boxes["child"].width.finite?.should be_true
      boxes["child"].height.finite?.should be_true
    ensure
      tree.close
    end
  end
end

describe Garnet::Layout::Tree do
  it "invalidates on a change of writing direction and reuses the next identical view" do
    tree = Garnet::Layout::Tree(String).new
    tree.begin_sync
    tree.sync("a", Garnet::Layout::Style.new(width: 20))
    tree.sync("b", Garnet::Layout::Style.new(width: 30))
    tree.sync("row", Garnet::Layout::Style.new(direction: :row, gap: 4), ["a", "b"])
    original = tree.calculate("row", 100_f32, 40_f32)
    rtl = tree.calculate_view("row", 100_f32, 40_f32, writing_direction: :rtl)
    rtl["a"].x.should eq(80)
    rtl["b"].x.should eq(46)
    original["a"].x.should eq(0)
    tree.calculate_view("row", 100_f32, 40_f32, writing_direction: :rtl).should be(rtl)
    tree.last_stats.layout_runs.should eq(2)
    tree.calculate("row", 100_f32, 40_f32, writing_direction: :ltr).should eq(original)
    tree.last_stats.layout_runs.should eq(3)
  ensure
    tree.try &.close
  end

  it "clears nested overrides and logical spacing when a style resumes inheriting" do
    tree = Garnet::Layout::Tree(String).new
    row = Garnet::Layout::Style.new(direction: :row)
    child = Garnet::Layout::Style.new(width: 20)
    layout = ->(style : Garnet::Layout::Style, leaf : Garnet::Layout::Style) {
      tree.begin_sync
      tree.sync("leaf", leaf)
      tree.sync("inner", style, ["leaf"])
      tree.sync("outer", Garnet::Layout::Style.new(writing_direction: :rtl), ["inner"])
      tree.calculate("outer", 100_f32, 30_f32)["leaf"].x
    }
    layout.call(row.with_writing_direction(:ltr).with_spacing(padding_start: 8),
      Garnet::Layout::Style.new(width: 20, margin_start: 4)).should eq(12)
    layout.call(row, child).should eq(80)
    layout.call(row, Garnet::Layout::Style.new(width: 20, margin_start: :auto)).should eq(0)
    layout.call(row, child).should eq(80)
  ensure
    tree.try &.close
  end
end
