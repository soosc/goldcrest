# Chooses the template someone's new meetings use unless they pick another.
class DefaultTemplatesController < ApplicationController
  def update
    key = params.expect(user: [ :default_template_key ])[:default_template_key].presence

    if Current.user.update(default_template_key: key)
      redirect_to note_templates_path, notice: key ? "New meetings use #{Current.user.default_template.name}." : "New meetings use no template.", status: :see_other
    else
      redirect_to note_templates_path, alert: "Choose a template you can use.", status: :see_other
    end
  end
end
