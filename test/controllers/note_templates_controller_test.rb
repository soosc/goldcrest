require "test_helper"

class NoteTemplatesControllerTest < ActionDispatch::IntegrationTest
  test "lists the built-in templates, the server's and your own, but not someone else's" do
    sign_in_as users(:one)

    get note_templates_path

    assert_response :success
    assert_select "h3", text: "Customer call"
    assert_select "h3", text: "Sales call"
    assert_select "h3", text: "Retro"
    assert_select "h3", text: /Two's secret/, count: 0
  end

  test "saves your own template" do
    sign_in_as users(:two)

    post note_templates_path, params: { note_template: { name: "Board meeting", sections: "Numbers\nAsks", server_wide: "1" } }

    assert_redirected_to note_templates_path
    assert_equal users(:two), NoteTemplate.find_by!(name: "Board meeting").user
  end

  test "an admin can save a template for everyone" do
    sign_in_as users(:one)

    post note_templates_path, params: { note_template: { name: "Board meeting", sections: "Numbers", server_wide: "1" } }

    assert_nil NoteTemplate.find_by!(name: "Board meeting").user_id
  end

  test "shows the form again when a template isn't valid" do
    sign_in_as users(:one)

    post note_templates_path, params: { note_template: { name: "", sections: "" } }

    assert_response :unprocessable_content
    assert_select ".errors"
  end

  test "edits and deletes your own template" do
    sign_in_as users(:one)

    get edit_note_template_path(note_templates(:retro))
    assert_response :success

    patch note_template_path(note_templates(:retro)), params: { note_template: { name: "Retrospective", sections: "Went well" } }
    assert_equal "Retrospective", note_templates(:retro).reload.name

    patch note_template_path(note_templates(:retro)), params: { note_template: { name: "" } }
    assert_response :unprocessable_content

    delete note_template_path(note_templates(:retro))
    assert_not NoteTemplate.exists?(note_templates(:retro).id)
  end

  test "only an admin can change the server's templates, and nobody can change someone else's" do
    sign_in_as users(:two)

    patch note_template_path(note_templates(:sales)), params: { note_template: { name: "Mine now" } }
    assert_response :not_found
    delete note_template_path(note_templates(:retro))
    assert_response :not_found
    assert_equal [ "Sales call", "Retro" ], [ note_templates(:sales).reload.name, note_templates(:retro).reload.name ]

    sign_in_as users(:one)
    patch note_template_path(note_templates(:sales)), params: { note_template: { name: "Sales" } }
    assert_equal "Sales", note_templates(:sales).reload.name
    get edit_note_template_path(note_templates(:two_private))
    assert_response :not_found
  end

  test "chooses the default template" do
    sign_in_as users(:two)

    patch default_template_path, params: { user: { default_template_key: "planning" } }
    assert_equal "planning", users(:two).reload.default_template_key

    patch default_template_path, params: { user: { default_template_key: note_templates(:retro).key } }
    assert_equal "Choose a template you can use.", flash[:alert]
    assert_equal "planning", users(:two).reload.default_template_key

    patch default_template_path, params: { user: { default_template_key: "" } }
    assert_nil users(:two).reload.default_template_key
  end
end
