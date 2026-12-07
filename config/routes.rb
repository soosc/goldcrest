Rails.application.routes.draw do
  resource :session
  resource :setup, only: %i[ new create ]
  resources :passwords, param: :token
  resources :api_tokens, only: %i[ index create destroy ]
  resources :connected_apps, only: :destroy
  resources :users, only: %i[ index create update destroy ] do
    resource :setup_link, only: :create, module: :users
    resource :oidc_identity, only: %i[ edit update ], module: :users
  end
  get "auth/organization/callback", to: "oidc_sessions#create"
  get "auth/failure", to: "oidc_sessions#failure"
  get "auth/google/callback", to: "google_calendars#create"
  resource :google_calendar, only: %i[ show destroy ], path: "calendar"
  resources :invitations, only: %i[ show update ], param: :token
  resource :settings, only: %i[ show update ]
  resources :note_templates, path: "templates", except: :show
  resource :default_template, only: :update
  resource :usage, only: :show, controller: "usage"
  resource :device_approval, only: %i[ show create destroy ], path: "device"
  resources :recordings, only: %i[ index show new create destroy ] do
    resource :processing, only: :create, module: :recordings
    resource :notes, only: %i[ edit update ], module: :recordings
    resource :rewrite, only: :create, module: :recordings
  end

  namespace :api do
    namespace :v1 do
      resource :account, only: :show
      resource :settings, only: :show
      resources :templates, only: :index
      resources :device_authorizations, only: :create
      resource :device_token, only: :create
      resource :meeting_brief, only: :create
      resources :calendar_events, only: :index
      resources :recordings, only: %i[ index show create ] do
        resource :processing, only: :create, module: :recordings
      end
    end
  end

  post "mcp" => "mcp#create", as: :mcp

  # OAuth for MCP clients: discovery, registration, approval and tokens.
  get ".well-known/oauth-protected-resource(/mcp)", to: "oauth/metadata#protected_resource", as: :oauth_protected_resource
  get ".well-known/oauth-authorization-server", to: "oauth/metadata#authorization_server", as: :oauth_authorization_server
  get "oauth/authorize", to: "oauth/authorizations#new", as: :oauth_authorization
  post "oauth/authorize", to: "oauth/authorizations#create"
  post "oauth/register", to: "oauth/clients#create", as: :oauth_registration
  post "oauth/token", to: "oauth/tokens#create", as: :oauth_token
  post "oauth/revoke", to: "oauth/revocations#create", as: :oauth_revocation
  match "oauth/:endpoint", to: "oauth/metadata#preflight", via: :options, constraints: { endpoint: /register|token|revoke/ }
  match ".well-known/*path", to: "oauth/metadata#preflight", via: :options
  match "mcp" => "mcp#unsupported", via: %i[ get delete ]

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  root "recordings#index"
end
