class Schedule < ApplicationRecord
  has_many :appointments, dependent: :destroy

  validates :date, presence: true, uniqueness: true

  def self.find_for_date!(date_string)
    find_by!(date: date_string)
  end

  def self.find_for_date(date_string)
    find_by(date: date_string)
  end

  def appointment_records
    appointments.map(&:to_h)
  end

  def replace_appointments(appointment_values)
    # requires_new: true forces a savepoint so the delete is atomic with the
    # subsequent inserts — otherwise a nested `transaction` joins the outer
    # transaction and the delete isn't undone when a later `save!` raises.
    #
    # We delete via `Appointment.where(...)` rather than `appointments.delete_all`
    # so the collection proxy's in-memory `target` is left untouched. Rails' savepoint
    # rollback restores the DB but does NOT restore the Ruby-side target, and Rails 7's
    # `pluck` reads from `target` when the association is loaded — which would leave
    # the caller seeing an empty collection after a rolled-back failure.
    transaction(requires_new: true) do
      save! if new_record?
      Appointment.where(schedule_id: id).delete_all
      appointment_values.each do |value|
        appointment = coerce_appointment(value)
        appointment.schedule = self
        appointment.save!
      end
      appointments.reload
      self
    end
  end

  def remove_appointment!(appointment_id)
    appointments.find_by(external_id: appointment_id)&.destroy!
    self
  end

  private

  def coerce_appointment(value)
    return value if value.is_a?(Appointment)

    Appointment.from_storage(value)
  end
end
