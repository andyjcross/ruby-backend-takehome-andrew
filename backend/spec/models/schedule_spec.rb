require "rails_helper"

RSpec.describe Schedule, type: :model do
  subject(:schedule) { described_class.create!(date: "2026-07-05") }

  describe "#appointment_records" do
    it "returns an empty array when the schedule has no appointments" do
      expect(schedule.appointment_records).to eq([])
    end

    it "returns each appointment's to_h in the response shape" do
      schedule.appointments.create!(
        external_id: "id-1", pet_name: "Briar", pet_type: "Hedgehog", time: "12:30 PM"
      )
      schedule.appointments.create!(
        external_id: "id-2", pet_name: "Nova", pet_type: "Cat", time: "9:00 AM"
      )

      expect(schedule.appointment_records).to contain_exactly(
        { id: "id-1", pet: { name: "Briar", type: "Hedgehog" }, time: "12:30 PM" },
        { id: "id-2", pet: { name: "Nova",  type: "Cat" },      time: "9:00 AM" }
      )
    end
  end
end
