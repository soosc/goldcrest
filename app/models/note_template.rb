# An outline for a meeting's notes, such as a one-on-one or a customer call: a heading for each section, with optional
# guidance after a colon. Goldcrest ships a few built-in templates; admins save templates for everyone on the server,
# and each person can save their own. A template's key is a built-in one's name or a saved one's id.
class NoteTemplate < ApplicationRecord
  NAME_LENGTH = 100
  SECTIONS_LENGTH = 5_000
  MAX_SECTIONS = 20
  MAX_PER_OWNER = 50

  # What a built-in template and a saved one have in common, so pages and the API can list them together.
  module Outline
    # Each section as a heading and its guidance, which may be nil.
    def outline
      sections.to_s.lines.filter_map do |line|
        heading, guidance = line.split(":", 2).map(&:squish)
        [ heading, guidance.presence ] if heading.present?
      end
    end
  end
  include Outline

  BuiltIn = Data.define(:key, :name, :sections) do
    include Outline

    def kind = "built_in"
  end

  BUILT_IN = [
    BuiltIn.new(key: "one-on-one", name: "One-on-one", sections: <<~SECTIONS),
      Updates: what each person reported since last time
      Wins and concerns
      Feedback: given in either direction
      Growth and goals
      Commitments: what each person will do before next time
    SECTIONS
    BuiltIn.new(key: "standup", name: "Standup", sections: <<~SECTIONS),
      Done since last time: by person
      Doing next: by person
      Blockers: and who offered to help
    SECTIONS
    BuiltIn.new(key: "customer-call", name: "Customer call", sections: <<~SECTIONS),
      About them: their role, team and situation
      Problems: what's hard for them now, in their own words
      Current tools: what they use today and what they think of it
      Questions and objections
      Next steps
    SECTIONS
    BuiltIn.new(key: "interview", name: "Job interview", sections: <<~SECTIONS),
      Background
      Strengths: with the examples they gave
      Concerns
      Questions they asked
      Overall impression
    SECTIONS
    BuiltIn.new(key: "planning", name: "Planning", sections: <<~SECTIONS)
      Goals
      Options considered: with the pros and cons people raised
      Plan: what was chosen and why
      Risks
      Owners and dates
    SECTIONS
  ].index_by(&:key).freeze

  belongs_to :user, optional: true

  # Whether an admin asked for the new template to be for everyone on the server. It isn't stored: such a template
  # simply has no user.
  attribute :server_wide, :boolean, default: false

  normalizes :name, with: ->(name) { name.squish }
  normalizes :sections, with: ->(sections) { sections.lines.map(&:squish).compact_blank.join("\n") }

  validates :name, presence: true, length: { maximum: NAME_LENGTH }, uniqueness: { scope: :user_id }
  validates :sections, presence: true, length: { maximum: SECTIONS_LENGTH }
  validate :not_too_many_sections
  validate :under_template_limit, on: :create

  scope :by_name, -> { order(:name, :id) }
  scope :server_wide, -> { where(user_id: nil) }
  scope :available_to, ->(user) { where(user_id: [ user.id, nil ]) }
  scope :editable_by, ->(user) { where(user_id: user.admin? ? [ user.id, nil ] : user.id) }

  class << self
    # The template a key names, if user may use it, or nil.
    def for(user, key)
      key = key.to_s
      BUILT_IN[key] || (available_to(user).find_by(id: key) if key.match?(/\A\d{1,18}\z/))
    end

    # Every template user may choose: the built-in ones, then the server's and their own.
    def choices_for(user)
      BUILT_IN.values + available_to(user).by_name.to_a
    end
  end

  def key
    id.to_s
  end

  def kind
    user_id ? "personal" : "server"
  end

  private
    def not_too_many_sections
      errors.add(:sections, "can have at most #{MAX_SECTIONS} lines") if sections.to_s.lines.size > MAX_SECTIONS
    end

    # Locks the owner's row, or the server's settings row for a server-wide template, so two creates at once can't both
    # squeeze in under the limit.
    def under_template_limit
      if user
        User.where(id: user_id).lock.pick(:id)
      else
        ServerSetting.where(id: ServerSetting.current.id).lock.pick(:id)
      end
      errors.add(:base, "There are #{MAX_PER_OWNER} templates here already. Delete one first.") if self.class.where(user_id:).count >= MAX_PER_OWNER
    end
end
