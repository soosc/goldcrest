json.connected true
json.events @events do |event|
  json.id event.id
  json.title event.title
  json.starts_at event.starts_at.to_f
  json.ends_at event.ends_at.to_f
  json.agenda event.agenda
  json.attendees event.attendees, :name, :current_user
end
