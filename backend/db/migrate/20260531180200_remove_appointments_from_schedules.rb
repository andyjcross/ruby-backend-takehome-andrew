class RemoveAppointmentsFromSchedules < ActiveRecord::Migration[7.0]
  def change
    remove_column :schedules, :appointments, :json, null: false, default: []
  end
end
