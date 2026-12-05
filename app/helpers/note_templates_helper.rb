module NoteTemplatesHelper
  TEMPLATE_GROUPS = { "built_in" => "Built in", "server" => "For everyone", "personal" => "Yours" }.freeze

  # The templates user can choose, grouped for a select, with the key of the selected one.
  def template_options(user, selected: nil)
    templates = NoteTemplate.choices_for(user).group_by(&:kind)
    groups = TEMPLATE_GROUPS.filter_map { |kind, label| [ label, templates[kind].map { [ it.name, it.key ] } ] if templates[kind] }
    grouped_options_for_select(groups, selected)
  end
end
