class UsageController < ApplicationController
  include AdminOnly

  def show
    @usage = RecordingUsage.new
  end
end
