# The admin's server-wide settings: where meetings are transcribed, and whether Macs send the audio.
class SettingsController < ApplicationController
  include AdminOnly

  before_action :set_settings

  def show
  end

  def update
    if @settings.update(params.expect(server_setting: %i[ transcription_location desktop_uploads_audio retention_days purge_confirmed ]))
      redirect_to settings_path, notice: "Saved. Desktop apps pick up the change before their next upload.", status: :see_other
    else
      render :show, status: :unprocessable_content
    end
  end

  private
    def set_settings
      @settings = ServerSetting.current
    end
end
