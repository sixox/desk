Rails.application.routes.draw do

  resources :zahras
  get 'user_manager_mappings/index'
  get 'user_manager_mappings/update'
  get 'payroll_attendances/index'
  get 'payroll_attendances/show'
  get 'home/index', to: 'home#index'  # Ensure this route exists
  get 'home/dashboard', to: 'home#dashboard'  # This should also exist
  get 'home/dashboard/previous', to: 'home#previous_dashboard', as: :previous_dashboard
  get 'home/dashboard'
  get 'game/quardo'
  get 'project_login', to: 'projects#project_login'
  post 'project_login', to: 'projects#authenticate'
  resources :vacations do
    member do
      patch "confirm", to: "vacations#confirm"
      get "confirm", to: "vacations#confirm"
    end
    collection do
      get 'managment'
      get 'by_user'
    end
  end
  devise_for :users
  root 'home#dashboard'
  resources :customers
  resources :pis do
    member do
      get :create_document_form
      post :create_document
      patch :create_document
      patch :update_temp
      get :update_temp_form
      patch :confirm_or_reject



      patch "assign_project_form", to: "pis#assign_project_form"
      get "assign_project", to: "pis#assign_project"


    end
    collection do

      get :new_temp
      post :create_temp
      delete :destroy_temp
    end
  end
  resources :projects do
    member do
      get :card
      get :time_line
      get :update_timeline
      get :turnover
      patch :finish_sales
      patch :finish_logistics

    end
    resources :ballance_projects
    resources :pis
    resources :cis
    resources :swifts
    resources :bookings do
      member do
        get 'edit_picked_up'
        get 'edit_status'
        get 'shipping'
        patch :update_images
        delete :delete_all_images
      end
      resources :release_requests do
        member do
          patch :confirm
        end
      end
    end
    collection do
      get :list
      get :export_csv
      get :turnovers
    end
  end
  resources :release_requests do
    member do
      patch :confirm
    end
    collection do
      get :unconfirmed
    end
  end
  resources :cis do
    resources :swifts
    member do
      get :toggle_sent
      patch :toggle_sent
    end
    collection do
      get :not_sent
    end
  end
  resources :ballances do
    resources :ballance_projects
    resources :spis
    resources :scis

    collection do
      get :sixox
    end
  end
  resources :feedback_assessments, path: "assessment-360", only: [:index, :new, :create, :show, :update] do
    collection do
      get :results
      get :export
    end
    member do
      get :result
    end
  end
  resources :suppliers
  get "cargo_atlas", to: "cargo_atlas#index", as: :cargo_atlas
  post "cargo_atlas/import", to: "cargo_atlas#import", as: :import_cargo_atlas

  resources :cars, only: [:index, :show] do
    collection do
      get :export_vins
      post :import
    end

    resources :swifts, only: [:new, :create]
  end

  resources :payment_orders do
    member do
      patch "confirm", to: "payment_orders#confirm"
      get "confirm", to: "payment_orders#confirm"
      patch "delivered", to: "payment_orders#delivered"
      get "delivered", to: "payment_orders#delivered"
      patch "reject", to: "payment_orders#reject"
      get "reject", to: "payment_orders#reject"
      patch "hamed_confirm", to: "payment_orders#hamed_confirm"
      patch :toggle_announce
      get :toggle_announce

    end
    collection do
      get 'not_paid'
      get 'not_confirmed'
      get 'finished'
      get 'pending'
      get 'not_delivered'
      get 'mine'
      get 'confirmable'
      get 'reports'
      get 'rejected'
      get :export
    end
    resources :comments
    
    resources :rial_receipts


  end
  resources :comments
  resources :clients do
    member do
      get "change_status", to: "clients_change_status"
    end
    resources :comments
  end
  resources :swifts do
    member do
      patch "confirm", to: "swifts#confirm"
      get "confirm", to: "swifts#confirm"
      patch "reject", to: "swifts#reject"
      get "reject", to: "swifts#reject"
      get 'edit_amount_before_confirm'
      patch :toggle_announce
      get :toggle_announce
    end
    collection do
      get 'unconfirmed'
    end
  end
  resources :banks do
    member do
      get :transactions
    end
    collection do
      get :transaction
      get :export
    end
  end

  resources :transfers do
    member do
      patch "confirm", to: "transfers#confirm"
      get "confirm", to: "transfers#confirm"
      patch "reject", to: "transfers#reject"
      get "reject", to: "transfers#reject"
    end
  end
  resources :deposits
  resources :reports do
    resources :comments
  end
  resources :prices do
    member do
      get "add_price", to: "prices#add_price"

    end
  end

  resources :letter_heads
  resources :accounts
  resources :documents
  resources :assessments do
    collection do
      get :form
      patch :update_form
      get :all
    end
  end

  resources :satisfaction_forms, only: [:index] do
    collection do
      patch :update_all  # Historical endpoint is now read-only
      get :result
      get :survey
      post :submit
      get :individual
      get :manage
      post :create_period
      patch :close_period
    end
  end

  resources :meeting_minutes, only: %i[index show new create] do
    patch :update_sharing, on: :member
    resources :comments, only: %i[new create]
  end

  get "meeting_minutes/:meeting_minute_id/attachments/:attachment_id",
      to: "meeting_minutes#download_attachment", as: :meeting_minute_attachment
  get "meeting_minutes/:meeting_minute_id/comments/:comment_id/files/:attachment_id",
      to: "meeting_minutes#download_comment_attachment", as: :meeting_minute_comment_attachment

  resources :meetings do
    resources :actions, only: [:new, :create, :edit, :update, :destroy]
  end

  resources :messages do
    member do
      get :add_observer
      post :add_observer
      post :add_tag
    end
    collection do
      get :unread
      get :sent
      get :received
      get :observed
    end
    resources :comments
  end


  resources :acts, only: [:create]

  resources :kpi_lists do
    resources :results do
      collection do
        get :bulk_new
        post :bulk_create
      end
    end
  end

  resources :candidates do
    # one-evaluation-per-department, REST as a singular resource, param: :department
    resource :candidate_evaluation, only: [:new, :create, :edit, :update, :show]
    member do
      get :profile  # read-only view of the candidate’s submitted portal form
    end
  end
  
  resources :stakeholder_survey_forms do
    collection do
      patch :update_all   # for submitting multiple answers at once
    end
  end

  resources :quarterly_evaluations do
    member do
      get :review
      patch :submit_review
    end
  end

  resources :experiences do
    resources :comments
  end

  namespace :candidate_portal do
    get  "login",  to: "sessions#new"
    post "login",  to: "sessions#create"
    delete "logout", to: "sessions#destroy"

    resource :profile, controller: "profile", only: [:edit, :update, :show]
  end

  resources :leads do
    member { patch :update_status }
    resources :lead_tasks, only: [:create, :update, :destroy] do
      member { patch :toggle_done }
    end
    collection { get :pipeline }
  end

# New tasks hub
resources :tasks, only: [:index]


namespace :api do
  namespace :wdms do
    post "transactions/bulk", to: "transactions#bulk_create"
  end
end

resources :remote_days
resources :payroll_months, only: [:index, :new, :create, :edit, :update, :show]
resources :payroll_months do
  resources :payroll_attendances, only: [:index, :show], param: :user_id
end
resource :user_manager_mappings, only: [:index, :update]
resources :salary_archives do



  collection do
    get :calculate_vacations
    get :manager_review
    patch :bulk_update_days
    get   :hr_review
    patch :hr_confirm_all
    get   :accounting_review
    patch :accounting_confirm_all
    patch :accounting_update_adjustments
    post :rebuild_last_month
    get :payslips

  end
end
resources :shamsi_months, only: [:new, :create]
get "/salary_admin", to: "salary_admin#index", as: :salary_admin
resources :shamsi_months do
  member do
    get  :edit_day_offs
    patch :update_day_offs
  end
end
resources :manual_entries, only: [:new, :create]
resources :overtime_entries, only: [:new, :create] do
  member do
    patch :toggle_confirm
  end
end

resources :salary_profiles, only: [] do
  collection do
    get  :bulk_edit
    patch :bulk_update
  end
end

resources :missions

resources :xtransfers do
  member do
    patch :toggle_pending
    delete :remove_document
    delete :remove_all_documents
  end

  collection do
    get :accounts
  end
  resources :comments

end


resources :exchanges do
  member do
    patch :toggle_pending
    delete :remove_document
    delete :remove_all_documents
  end

  collection do
    get :accounts
  end
end

resources :remittances do
  member do
    delete :remove_document
    delete :remove_all_documents
  end

  collection do
    get :accounts
  end
end

resources :xpayments do
  member do
    delete :remove_document
    delete :remove_all_documents
  end

  collection do
    get :accounts
  end
end

resources :organizations

resources :xaccounts

resources :xtransactions

get "/cardex", to: "cardex#show", as: :cardex










get 'member/:id', to: 'members#show', as: 'member'
patch 'member/:id/personnel_contact', to: 'members#update_personnel_contact', as: 'member_personnel_contact'
post 'member/:id/personnel_documents', to: 'members#upload_personnel_document', as: 'member_personnel_documents'
patch 'member/:id/personnel_documents/applicability', to: 'members#update_document_applicability', as: 'member_document_applicability'
get 'member/:id/personnel_documents/:attachment_id', to: 'members#download_personnel_document', as: 'member_personnel_document'
delete 'member/:id/personnel_documents/:attachment_id', to: 'members#delete_personnel_document', as: 'delete_member_personnel_document'
get 'edit_description', to: 'members#edit_description', as: 'edit_member_description'
patch 'update_description', to: 'members#update_description', as: 'update_member_description'
get 'edit_personal_details', to: 'members#edit_personal_details', as: 'edit_member_personal_details'
patch 'update_personal_details', to: 'members#update_personal_details', as: 'update_member_personal_details'
  # get 'members/signatures', to: 'members#signatures', as: 'members_signatures'
  # patch 'members/update_signatures', to: 'members#update_signatures', as: 'update_members_signatures'


    # get 'edit_booking_picked_up', to: 'bookings#edit_booking_picked_up', as: 'edit_booking_picked_up'



  end
