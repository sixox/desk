class CargoAtlasController < ApplicationController
  before_action :authenticate_user!
  before_action :require_import_access, only: :import

  def index
    @cargo_project = CargoCsv.project_number(params[:project]) if params[:project].present?
    @cargo = CargoSnapshot.atlas(project: @cargo_project)
    response.headers["Cache-Control"] = "private, no-store"
  end

  def import
    snapshot, created = CargoSnapshot.import!(params[:file], user: current_user)
    message = created ? "Cargo snapshot updated: #{snapshot.lots.size} lots." : "This snapshot is already current."
    redirect_to cargo_atlas_path, notice: message, status: :see_other
  rescue CargoCsv::ImportError => error
    redirect_to cargo_atlas_path, alert: error.message, status: :see_other
  rescue ActiveRecord::ActiveRecordError => error
    Rails.logger.error("Cargo import failed: #{error.class}")
    redirect_to cargo_atlas_path, alert: "Import failed. The existing snapshot was not changed.", status: :see_other
  end

  private

  # Same uploader permission as Cars.
  def require_import_access
    head :forbidden unless current_user.id == 31
  end
end
