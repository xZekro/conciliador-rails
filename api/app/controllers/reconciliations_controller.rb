class ReconciliationsController < ApplicationController
  def create
    render json: Reconciler.call.to_h, status: :created
  end
end
