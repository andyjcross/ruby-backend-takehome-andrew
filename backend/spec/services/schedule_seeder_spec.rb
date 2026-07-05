require "rails_helper"

RSpec.describe ScheduleSeeder do
  subject(:seeder) { described_class.new(date: date, client: client) }

  let(:date) { "2026-07-04" }
  let(:client) { instance_double(PetPocketbook::Client) }

  def build_appointment(name:, type:, time:)
    Appointment.new(
      external_id: SecureRandom.uuid,
      pet_name: name,
      pet_type: type,
      time: time
    )
  end

  describe "#call" do
    context "when a Schedule already exists for the date" do
      let!(:existing) { Schedule.create!(date: date) }

      it "returns the existing Schedule" do
        allow(client).to receive(:fetch_schedule)
        expect(seeder.call).to eq(existing)
      end

      it "does not fetch from the upstream" do
        allow(client).to receive(:fetch_schedule)
        seeder.call
        expect(client).not_to have_received(:fetch_schedule)
      end
    end

    context "when no Schedule exists" do
      let(:upstream_appointments) do
        [
          build_appointment(name: "Briar", type: "Hedgehog", time: "12:30 PM"),
          build_appointment(name: "Nova",  type: "Cat",      time: "9:00 AM")
        ]
      end

      before do
        allow(client).to receive(:fetch_schedule).and_return(upstream_appointments)
      end

      it "creates a Schedule for the date" do
        expect { seeder.call }.to change { Schedule.count }.by(1)
      end

      it "returns a persisted Schedule for the date" do
        result = seeder.call
        expect(result).to be_a(Schedule)
        expect(result).to be_persisted
        expect(result.date.to_s).to eq(date)
      end

      it "attaches the upstream appointments as persisted rows" do
        result = seeder.call
        expect(result.appointments).to all(be_persisted)
        expect(result.appointments.map(&:pet_name)).to contain_exactly("Briar", "Nova")
        expect(result.appointments.map(&:pet_type)).to contain_exactly("Hedgehog", "Cat")
        expect(result.appointments.map(&:time)).to contain_exactly("12:30 PM", "9:00 AM")
      end
    end

    context "when the upstream client raises UpstreamError" do
      before do
        allow(client).to receive(:fetch_schedule)
          .and_raise(PetPocketbook::Client::UpstreamError.new("boom"))
      end

      it "propagates the error" do
        expect { seeder.call }.to raise_error(PetPocketbook::Client::UpstreamError)
      end

      it "does not create a Schedule" do
        expect { seeder.call rescue nil }.not_to change { Schedule.count }
      end
    end

    context "when another request creates the Schedule between the find and the insert" do
      let!(:existing) { Schedule.create!(date: date) }

      before do
        # Simulate the race: our `find_for_date` check sees nothing, so we
        # proceed to create!, which then races with the unique index and
        # raises RecordNotUnique. The rescue calls `find_for_date!` (a
        # different method, not stubbed) which returns the existing row.
        allow(Schedule).to receive(:find_for_date).with(date).and_return(nil)
        allow(client).to receive(:fetch_schedule).and_return([])
      end

      it "returns the existing Schedule via the rescue path" do
        expect(seeder.call).to eq(existing)
      end

      it "does not create a duplicate Schedule" do
        expect { seeder.call }.not_to change { Schedule.count }
      end
    end

    context "when an appointment fails validation" do
      before do
        invalid = Appointment.new(external_id: nil, pet_name: nil, pet_type: nil, time: nil)
        allow(client).to receive(:fetch_schedule).and_return([invalid])
      end

      it "returns a persisted Schedule for the date" do
        result = seeder.call
        expect(result).to be_a(Schedule)
        expect(result).to be_persisted
        expect(result.date.to_s).to eq(date)
      end
    end
  end
end
