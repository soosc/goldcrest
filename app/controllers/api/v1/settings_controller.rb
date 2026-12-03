# Tells the desktop app how this server wants meetings sent: transcribed on the server from the audio, or on the Mac,
# with or without the audio.
class Api::V1::SettingsController < Api::V1::BaseController
  def show
    @settings = ServerSetting.current
  end
end
