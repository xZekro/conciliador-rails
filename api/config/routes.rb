Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  post "imports/movements", to: "imports#movements"
  post "imports/invoices", to: "imports#invoices"
  post "reconciliations", to: "reconciliations#create"
  resources :matches, only: %i[index show] do
    member do
      post :confirm
      post :reject
    end
  end
  get "collections", to: "collections#index"
  get "reports/summary", to: "reports#summary"
  get "audit_events", to: "audit_events#index"
end
