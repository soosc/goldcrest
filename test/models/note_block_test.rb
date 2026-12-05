require "test_helper"

class NoteBlockTest < ActiveSupport::TestCase
  test "tidies a block of the model's answer" do
    block = NoteBlock.from_model("style" => "point", "depth" => 7, "text" => "  Ships   this week ", "from_your_notes" => false,
      "transcript_at_seconds" => [ 12, 12, -3, "x", 0, 99_999_999 ])

    assert_equal [ "point", 2, "Ships this week", false ], [ block.style, block.depth, block.text, block.from_notes ]
    assert_equal [ 12_000, 0, 1.day.in_milliseconds ], block.transcript_at_ms
  end

  test "makes do with an odd style, keeps headings at the top level, and drops what it can't use" do
    assert_equal "point", NoteBlock.from_model("style" => "table", "text" => "Hi").style
    assert_equal 0, NoteBlock.from_model("style" => "heading", "depth" => 2, "text" => "Hi").depth
    assert_equal NoteBlock::TEXT_LENGTH, NoteBlock.from_model("style" => "paragraph", "text" => "x" * 5_000).text.length
    assert_nil NoteBlock.from_model("style" => "point", "text" => "  ")
    assert_nil NoteBlock.from_model("junk")
  end

  test "writes blocks as editable lines" do
    lines = [
      NoteBlock.new(style: "heading", depth: 0, text: "Pricing", from_notes: true, transcript_at_ms: []),
      NoteBlock.new(style: "point", depth: 1, text: "Too high for SMB", from_notes: false, transcript_at_ms: [ 1000 ]),
      NoteBlock.new(style: "paragraph", depth: 0, text: "Otherwise fine.", from_notes: false, transcript_at_ms: [])
    ].map(&:to_line)

    assert_equal [ "# Pricing", "  - Too high for SMB", "Otherwise fine." ], lines
  end

  test "reading edited text keeps unchanged lines as they were and makes changed ones the owner's" do
    added = NoteBlock.new(style: "point", depth: 1, text: "Too high for SMB", from_notes: false, transcript_at_ms: [ 1000 ])
    reworded = NoteBlock.new(style: "point", depth: 0, text: "Dana owns it", from_notes: false, transcript_at_ms: [ 2000 ])

    blocks = NoteBlock.parse("## Pricing\r\n  - Too high for SMB\r\n\r\n- Dana owns the migration\r\n    * deep\r\nA thought.\n-\n", [ added, reworded ])

    assert_equal [ "heading", "point", "point", "point", "paragraph" ], blocks.map(&:style)
    assert_equal [ "Pricing", "Too high for SMB", "Dana owns the migration", "deep", "A thought." ], blocks.map(&:text)
    assert_equal [ 0, 1, 0, 2, 0 ], blocks.map(&:depth)
    assert_equal [ true, false, true, true, true ], blocks.map(&:from_notes)
    assert_equal [ [], [ 1000 ], [], [], [] ], blocks.map(&:transcript_at_ms)
  end

  test "keeps at most MAX_BLOCKS lines" do
    assert_equal NoteBlock::MAX_BLOCKS, NoteBlock.parse("- x\n" * (NoteBlock::MAX_BLOCKS + 5)).size
  end

  test "round-trips through a recording's column" do
    block = NoteBlock.new(style: "point", depth: 1, text: "Hi", from_notes: false, transcript_at_ms: [ 3000 ])

    assert_equal block, NoteBlock.load(JSON.parse(block.to_h.to_json))
  end
end
