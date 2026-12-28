require "json"
require "digest"

class CargoSnapshot < ApplicationRecord
  belongs_to :uploaded_by, class_name: "User", optional: true

  def lots
    JSON.parse(payload)
  end

  # A snapshot is append-only. A malformed upload must never replace a good
  # one, and projects, PIs and other Desk records are never modified.
  def self.import!(file, user:)
    unless file.respond_to?(:read) && file.respond_to?(:original_filename) &&
           File.extname(file.original_filename.to_s).casecmp?(".csv")
      raise CargoCsv::ImportError, "Choose a CSV UTF-8 file exported from the workbook."
    end

    contents = file.read(CargoCsv::MAX_BYTES + 1)
    parsed = CargoCsv.parse(contents)
    checksum = Digest::SHA256.hexdigest(contents)
    latest = order(id: :desc).first
    return [latest, false] if latest&.checksum == checksum

    snapshot = create!(filename: File.basename(file.original_filename.to_s).first(255), checksum: checksum,
                       payload: JSON.generate(parsed), uploaded_by: user)
    [snapshot, true]
  end

  def self.atlas(project: nil)
    latest, previous = order(id: :desc).limit(2).to_a
    rows = latest ? latest.lots : []
    old_rows = previous ? previous.lots : []
    numbers = (rows + old_rows).filter_map { |row| row["project_number"] }.uniq
    ids = Project.where(number: numbers).pluck(:number, :id).to_h
    CargoAtlas.new(lots: rows, snapshot: latest, previous_lots: previous ? old_rows : nil,
                   previous_snapshot: previous, project: project, project_ids: ids)
  end
end
