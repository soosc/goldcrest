# For pages only an admin can use. Anyone else gets the answer a page that doesn't exist would give.
module AdminOnly
  extend ActiveSupport::Concern

  included do
    before_action :require_admin
  end

  private
    def require_admin
      head :not_found unless Current.user.admin?
    end
end
