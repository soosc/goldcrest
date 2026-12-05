require "test_helper"

class NoteTemplateTest < ActiveSupport::TestCase
  test "reads each section as a heading and optional guidance" do
    assert_equal [ [ "Went well", nil ], [ "Didn't go well", "and why" ], [ "Try next time", nil ] ], note_templates(:retro).outline
    assert_equal [ "Updates", "what each person reported since last time" ], NoteTemplate::BUILT_IN.fetch("one-on-one").outline.first
  end

  test "finds the built-in templates, the server's and the person's own, but not someone else's" do
    user = users(:one)

    assert_equal "Standup", NoteTemplate.for(user, "standup").name
    assert_equal note_templates(:retro), NoteTemplate.for(user, note_templates(:retro).id)
    assert_equal note_templates(:sales), NoteTemplate.for(user, note_templates(:sales).key)
    assert_nil NoteTemplate.for(user, note_templates(:two_private).id)
    assert_nil NoteTemplate.for(user, "nope")
    assert_nil NoteTemplate.for(user, "1 OR 1=1")
  end

  test "lists the built-in templates, then the server's and the person's own" do
    choices = NoteTemplate.choices_for(users(:one))

    assert_equal NoteTemplate::BUILT_IN.values, choices.first(NoteTemplate::BUILT_IN.size)
    assert_equal [ "Retro", "Sales call" ], choices.drop(NoteTemplate::BUILT_IN.size).map(&:name)
    assert_equal %w[ personal server ], choices.drop(NoteTemplate::BUILT_IN.size).map(&:kind)
  end

  test "an admin can change the server's templates; everyone can change only their own" do
    assert_equal [ note_templates(:retro), note_templates(:sales) ].sort, NoteTemplate.editable_by(users(:one)).sort
    assert_equal [ note_templates(:two_private) ], NoteTemplate.editable_by(users(:two)).to_a
  end

  test "tidies sections and limits how many there are" do
    template = users(:one).note_templates.create!(name: "  Board  meeting ", sections: "  Numbers  \n\n\nAsks  \n")
    assert_equal [ "Board meeting", "Numbers\nAsks" ], [ template.name, template.sections ]

    template.sections = Array.new(NoteTemplate::MAX_SECTIONS + 1) { "Section #{it}" }.join("\n")
    assert_not template.valid?
    assert_predicate template.errors[:sections], :any?
  end

  test "names are unique for each owner, and among the server's templates" do
    assert_not users(:one).note_templates.new(name: "Retro", sections: "A").valid?
    assert users(:two).note_templates.new(name: "Retro", sections: "A").valid?
    assert_not NoteTemplate.new(name: "Sales call", sections: "A").valid?
  end

  test "caps how many templates each owner has" do
    stub_const(NoteTemplate, :MAX_PER_OWNER, 1) do
      assert_not users(:one).note_templates.create(name: "Another", sections: "A").persisted?
      assert_not NoteTemplate.create(name: "Another", sections: "A").persisted?
    end
  end
end
