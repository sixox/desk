class AddPayTypeSnapshotToSalaryArchives < ActiveRecord::Migration[7.0]
  def change
    # Null intentionally preserves the calculation of existing historical payslips.
    add_column :salary_archives, :pay_type_snapshot, :string
  end
end
