# frozen_string_literal: true

FacebookDataDeletion::Engine.routes.draw do
  post "/" => "requests#create"
  get "/:code" => "requests#show", :constraints => { code: /[A-Za-z0-9]+/ }
end

Discourse::Application.routes.draw do
  mount ::FacebookDataDeletion::Engine, at: "/facebook/data-deletion-request"
end
