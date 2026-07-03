class CreateAppointments < ActiveRecord::Migration[7.0]
  def change
    create_table :appointments do |t|
      t.references :schedule, null: false, foreign_key: true
      t.string :external_id, null: false
      t.string :pet_name, null: false
      t.string :pet_type, null: false
      t.string :time, null: false

      t.timestamps
    end

    add_index :appointments, :external_id, unique: true
  end
end
