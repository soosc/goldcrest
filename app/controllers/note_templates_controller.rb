# The templates someone can write notes with: the built-in ones, the server's and their own. Anyone can save their own;
# admins can also save templates for everyone on the server.
class NoteTemplatesController < ApplicationController
  rate_limit to: 30, within: 1.hour, only: :create, with: -> { redirect_to note_templates_path, alert: "That's a lot of templates. Try again later." }

  before_action :set_template, only: %i[ edit update destroy ]

  def index
    @templates = NoteTemplate.available_to(Current.user).by_name.to_a
  end

  def new
    @template = Current.user.note_templates.new
  end

  def edit
  end

  def create
    @template = NoteTemplate.new(template_params.merge(server_wide: server_wide?))
    @template.user = Current.user unless @template.server_wide

    if @template.save
      redirect_to note_templates_path, notice: "Saved #{@template.name}.", status: :see_other
    else
      render :new, status: :unprocessable_content
    end
  end

  def update
    if @template.update(template_params)
      redirect_to note_templates_path, notice: "Saved #{@template.name}. Meetings written with it before keep their notes.", status: :see_other
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @template.destroy!
    redirect_to note_templates_path, notice: "Deleted #{@template.name}.", status: :see_other
  end

  private
    # Someone can change their own templates; an admin can also change the server's.
    def set_template
      @template = NoteTemplate.editable_by(Current.user).find(params.expect(:id))
    end

    def template_params
      params.expect(note_template: %i[ name sections ])
    end

    def server_wide?
      Current.user.admin? && params.dig(:note_template, :server_wide) == "1"
    end
end
