Rails.application.routes.draw do
  root "home#index"
  get "pricing", to: "home#pricing", as: :pricing
  resource :registration, only: %i[ new create ]
  resource :session, only: %i[ new create destroy ]
  # Tokens are query/form parameters so Rails filters them from request logs.
  resource :password, only: %i[ new create edit update ]
  resource :invitation, only: %i[ show update ], controller: "invitations"
  resource :guest_return, only: %i[new create show update]
  resource :guest_invitation, only: %i[show create]
  resource :guest_room, only: %i[show destroy] do
    get "board/:post_id", action: :board_post, as: :board_post
    post "board/:post_id/comments", action: :board_post_comment, as: :board_post_comments
    post "tasks/:task_id/comments", action: :task_comment, as: :task_comments
    patch "tasks/:task_id", action: :task, as: :task
    get :notifications
    get :mentions, action: :notifications
    patch :notification
    patch :read_all_notifications
    patch :preferences
    get :messages
    post :message
    post :submit
    post :review
  end
  resources :artifacts, only: :show
  resources :studios, only: %i[ index show new create edit update ] do
    nested do
      scope path: "assistant", as: :assistant do
        resources :threads, controller: "pm_assistant_threads", only: %i[index create show destroy] do
          post :confirm, to: "pm_assistant_confirmations#create"
          post :cancel, to: "pm_assistant_confirmations#destroy"
        end
        post "runs", to: "pm_assistant_runs#create"
        post "transcribe", to: "pm_assistant_transcriptions#create"
      end
    end

    patch :default, on: :member
    # @impl WORKSPACE_SEARCH.query
    get "search", to: "searches#show", as: :search
    get "identity/:kind", to: "studio_identities#show", as: :identity
    patch "identity/:kind", to: "studio_identities#update"
    patch "identity/:kind/confirm", to: "studio_identities#confirm", as: :confirm_identity
    resources :notifications, only: %i[index update] do
      get :mentions, on: :collection, action: :index
      patch :read_all, on: :collection
      patch :preferences, on: :collection
    end
    resources :memberships, only: :destroy do
      patch :transfer, on: :member
    end
    # @impl STUDIO_CLIENTS.registry
    resources :clients, except: :destroy do
      member do
        patch :archive
        patch :restore
      end
    end
    # @impl STUDIO_CLIENTS.people
    # @impl STUDIO_CLIENTS.affiliation
    resources :people, except: :destroy do
      patch :affiliation, on: :collection
    end
    resources :templates, except: %i[show destroy]
    resources :tasks, only: %i[index create], controller: "studio_tasks"
    resources :files, only: %i[index create], controller: "studio_files"
    resources :messages, only: :index, controller: "studio_messages"
    resources :projects, except: :destroy do
      patch :favorite, on: :member
      resources :project_memberships, only: %i[create destroy]
      resources :tasks, only: %i[show update], controller: "task_details" do
        resources :subtasks, only: %i[create update destroy], controller: "task_subtasks" do
          patch :move, on: :member
        end
        member do
          get :comments_popover
          post :comment
          post :attach
          delete "attachments/:artifact_id", action: :detach, as: :detach
        end
      end
      resources :board_posts, path: "board" do
        member do
          post :comment
          patch :pin
          post :attach
          delete "attachments/:artifact_id", action: :detach, as: :detach
        end
      end
      resources :decisions, only: %i[index show new create update] do
        member do
          post :override
          patch :archive
          patch :restore
          post :comment
        end
      end
      resources :comments, only: %i[index create]
      resources :artifacts, only: %i[index create destroy], controller: "project_artifacts", path: "files"
      resources :money_entries, path: "money", except: :destroy do
        member do
          post :settle
          post :reverse
        end
      end
      resources :engagements, except: :destroy do
        member do
          post :invite
          patch :close
          patch :share
          post :reference
        end
      end
      resources :conversations, only: %i[index show create] do
      member { get :messages }
        member do
          post :message
          post :decision
        end
      end
      get "deliverables/:deliverable_id/submissions", to: "submissions#show", as: :submission
      post "deliverables/:deliverable_id/submissions", to: "submissions#create"
      post "deliverables/:deliverable_id/review", to: "submissions#review", as: :review
      member do
        get :work
        patch :layout
        patch :criterion
      end
      post "work/:kind/:id/dependencies", to: "work_relations#create", as: :work_dependencies
      delete "work/:kind/:id/dependencies/:dependency_id", to: "work_relations#destroy", as: :work_dependency
      post "work/:kind/:id/impact_notes", to: "work_relations#note", as: :work_impact_notes
      get "work/:kind/new", to: "work_items#new", as: :new_work_item
      post "work/:kind", to: "work_items#create", as: :work_items
      get "work/:kind/:id/edit", to: "work_items#edit", as: :edit_work_item
      patch "work/:kind/:id", to: "work_items#update", as: :work_item
      delete "work/:kind/:id", to: "work_items#destroy"
      post "work/:kind/:id/restore", to: "work_items#restore", as: :restore_work_item
      patch "work/:kind/:id/move", to: "work_items#move", as: :move_work_item
    end
    resources :invitations, only: %i[ create destroy ]
  end
  get "up" => "rails/health#show", as: :rails_health_check
end
