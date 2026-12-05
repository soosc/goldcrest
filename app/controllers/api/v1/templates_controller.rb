# The templates the token's owner can write notes with, and which one their meetings use unless they pick another.
class Api::V1::TemplatesController < Api::V1::BaseController
  def index
    @templates = NoteTemplate.choices_for(Current.user)
  end
end
