json.default Current.user.default_template&.key
json.templates @templates do |template|
  json.key template.key
  json.name template.name
  json.kind template.kind
  json.sections template.outline do |heading, guidance|
    json.heading heading
    json.guidance guidance
  end
end
