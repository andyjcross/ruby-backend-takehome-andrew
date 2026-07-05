require "rails_helper"

RSpec.describe Schedule, type: :model do
  subject(:schedule) { described_class.create!(date: "2026-07-05") }

  describe "#replace_appointments" do
    let(:value) do
      {
        "id" => "id-1",
        "pet" => { "name" => "Briar", "type" => "Hedgehog" },
        "time" => "12:30 PM"
      }
    end

    it "persists an unpersisted schedule" do
      unsaved = described_class.new(date: "2026-07-10")
      unsaved.replace_appointments([])
      expect(unsaved).to be_persisted
    end

    it "creates appointments from the value hashes and leaves the association fresh" do
      schedule.replace_appointments([value])
      # No .reload — the impl must keep the association cache in sync so the
      # controller can serialize the payload without an extra query.
      expect(schedule.appointments).to contain_exactly(
        have_attributes(
          external_id: "id-1", pet_name: "Briar", pet_type: "Hedgehog", time: "12:30 PM"
        )
      )
    end

    it "replaces existing appointments (deletes prior rows)" do
      schedule.appointments.create!(
        external_id: "old", pet_name: "Old", pet_type: "Cat", time: "8:00 AM"
      )
      schedule.replace_appointments([value])
      expect(schedule.appointments.pluck(:external_id)).to contain_exactly("id-1")
    end

    it "rolls back and preserves existing appointments when a new one is invalid" do
      schedule.appointments.create!(
        external_id: "keeper", pet_name: "Keeper", pet_type: "Cat", time: "8:00 AM"
      )
      invalid = { "id" => nil, "pet" => nil, "time" => nil }

      expect { schedule.replace_appointments([invalid]) }
        .to raise_error(ActiveRecord::RecordInvalid)
      expect(schedule.appointments.pluck(:external_id)).to contain_exactly("keeper")
    end

    it "returns self" do
      expect(schedule.replace_appointments([])).to eq(schedule)
    end
  end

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
