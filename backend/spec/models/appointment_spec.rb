require "rails_helper"

RSpec.describe Appointment, type: :model do
  describe ".from_upstream" do
    let(:raw) do
      {
        "pet" => { "name" => "Briar", "type" => "Hedgehog" },
        "time" => "12:30 PM"
      }
    end

    it "returns an unpersisted Appointment" do
      appointment = described_class.from_upstream(raw)
      expect(appointment).to be_a(Appointment)
      expect(appointment).to be_new_record
    end

    it "maps pet.name to pet_name, pet.type to pet_type, and time" do
      appointment = described_class.from_upstream(raw)
      expect(appointment.pet_name).to eq("Briar")
      expect(appointment.pet_type).to eq("Hedgehog")
      expect(appointment.time).to eq("12:30 PM")
    end

    it "assigns a UUID external_id" do
      expect(described_class.from_upstream(raw).external_id).to match(UUID_PATTERN)
    end

    it "assigns a fresh UUID on each call" do
      first_id  = described_class.from_upstream(raw).external_id
      second_id = described_class.from_upstream(raw).external_id
      expect(first_id).not_to eq(second_id)
    end

    context "when the pet hash is missing" do
      let(:raw) { { "time" => "9:00 AM" } }

      it "leaves pet_name and pet_type nil (presence validation will catch it at save time)" do
        appointment = described_class.from_upstream(raw)
        expect(appointment.pet_name).to be_nil
        expect(appointment.pet_type).to be_nil
      end
    end

    context "when the time is missing" do
      let(:raw) { { "pet" => { "name" => "Nova", "type" => "Cat" } } }

      it "leaves time nil" do
        expect(described_class.from_upstream(raw).time).to be_nil
      end
    end
  end

  describe ".from_storage" do
    let(:raw) do
      {
        "id" => "abc-123",
        "pet" => { "name" => "Briar", "type" => "Hedgehog" },
        "time" => "12:30 PM"
      }
    end

    it "returns an unpersisted Appointment" do
      appointment = described_class.from_storage(raw)
      expect(appointment).to be_a(Appointment)
      expect(appointment).to be_new_record
    end

    it "maps id → external_id, pet.name → pet_name, pet.type → pet_type, and time verbatim" do
      appointment = described_class.from_storage(raw)
      expect(appointment.external_id).to eq("abc-123")
      expect(appointment.pet_name).to eq("Briar")
      expect(appointment.pet_type).to eq("Hedgehog")
      expect(appointment.time).to eq("12:30 PM")
    end
  end

  describe "#to_h" do
    let(:appointment) do
      described_class.new(
        external_id: "b7f0f5e2-4a5f-4d3f-9c2a-1234567890ab",
        pet_name: "Briar",
        pet_type: "Hedgehog",
        time: "12:30 PM"
      )
    end

    it "returns the API response shape the React app consumes" do
      expect(appointment.to_h).to eq(
        id: "b7f0f5e2-4a5f-4d3f-9c2a-1234567890ab",
        pet: { name: "Briar", type: "Hedgehog" },
        time: "12:30 PM"
      )
    end
  end
end
