Rails.application.routes.draw do
  resource :session
  resource :mfa_challenge, only: %i[new create destroy], path: "mfa"
  resource :settings, only: %i[show update]
  post "settings/email-change", to: "email_changes#create", as: :settings_email_change
  resource :settings_mfa_enrollment, only: %i[show create update destroy],
    path: "settings/security/mfa/enrollment",
    controller: "mfa_enrollments"
  post "settings/security/mfa/recovery-codes", to: "mfa_recovery_codes#create",
    as: :settings_mfa_recovery_codes
  post "settings/security/mfa/re-enrollment", to: "mfa_reenrollments#create",
    as: :settings_mfa_reenrollment
  delete "settings/sessions/others", to: "settings#destroy_other_sessions", as: :other_settings_sessions
  resource :email_change_confirmation, only: %i[show create], path: "email-change-confirmation"
  resource :registration, only: %i[new create]
  get "signup", to: "registrations#new", as: :signup
  get "email-verifications", to: "email_verifications#show", as: :email_verification
  post "email-verifications", to: "email_verifications#create"
  get "email-verifications/resend", to: "email_verifications#new", as: :new_email_verification
  post "email-verifications/resend", to: "email_verifications#resend", as: :resend_email_verification
  resources :passwords, param: :token
  resources :invitations, only: %i[edit update], param: :token
  namespace :webhooks do
    post :stripe, to: "stripe#create"
  end
  get "billing/checkout", to: "billing/checkouts#show", as: :billing_checkout
  post "billing/checkout", to: "billing/checkouts#create"
  get "billing/checkout/success", to: "billing/checkouts#success", as: :billing_checkout_success
  get "billing/checkout/cancel", to: "billing/checkouts#cancel", as: :billing_checkout_cancel
  post "billing/reactivation", to: "billing/reactivations#create", as: :billing_reactivation
  post "billing/portal", to: "billing/portal_sessions#create", as: :billing_portal
  resources :account_export_requests, only: :create

  get "/404", to: "errors#not_found", as: :not_found
  get "/422", to: "errors#unprocessable_entity"
  get "/500", to: "errors#internal_server_error"

  # Keep the host-constrained marketing root before the authenticated application root so
  # non-marketing hosts fall through to the dashboard.
  constraints ->(request) { PublicSite::MARKETING_HOSTS.include?(request.host) } do
    PublicSite::PAGE_PATHS.each do |action, path|
      get path, to: "marketing##{action}", as: path == "/" ? :marketing_root : "marketing_#{action}"
    end
  end

  # Shared staging uses the production Rails environment, so constrain the public preview to its
  # exact hostname while preserving the authenticated staging root.
  constraints ->(request) { request.host == "staging.boat-binder.com" } do
    get "marketing-preview", to: "marketing#show", as: :marketing_preview
  end

  get "robots.txt", to: "discovery#robots", format: false
  get "sitemap.xml", to: "discovery#sitemap", format: false, defaults: { format: :xml },
    constraints: ->(request) { PublicSite.production_marketing_host?(request.host) && request.host == PublicSite::CANONICAL_HOST }

  root "dashboard#index"

  get "accounts", to: "accounts#index", as: :accounts
  resources :owners, controller: :accounts, except: %i[destroy] do
    post :activate_managed_service, on: :member
    post :revoke_managed_service, on: :member
  end

  resources :vessels do
    delete :primary_photo, on: :member, action: :destroy_primary_photo
    resource :access_information, only: :update, controller: :vessel_access_information do
      post :reveal
      post :hide
    end
    resources :service_visits, only: %i[index new create show edit update] do
      get :report, on: :member
      post :resend_summary, on: :member
      patch :complete_follow_up, on: :member
      patch :reopen_follow_up, on: :member
    end
    resources :documents, only: %i[new create destroy]
    resources :binder_notes, only: %i[create edit update destroy]
    resources :batteries, controller: :asset_batteries, except: %i[index show]
  end

  resources :documents, only: %i[index show new create edit update destroy]
  get "documents/:document_id/file", to: "attachments#document_file", as: :document_file
  get "vessels/:vessel_id/primary-photo", to: "attachments#vessel_primary_photo", as: :vessel_primary_photo
  get "vessels/:vessel_id/service-visits/:service_visit_id/photos/:id",
    to: "attachments#service_visit_photo", as: :service_visit_photo
  resources :reminders, only: %i[index new create edit update]
  resources :service_visits, only: %i[index]
  get "users", to: redirect("/admin/users")

  namespace :admin do
    resources :account_export_requests, only: %i[index show update]
    resources :users, except: %i[show destroy] do
      post :resend_invitation, on: :member
    end
  end

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  # root "posts#index"
end
