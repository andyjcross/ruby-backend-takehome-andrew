class ScheduleSeeder
  def initialize(date:, client: PetPocketbook::Client.new)
    @date = date
    @client = client
  end

  def call
    existing = Schedule.find_for_date(@date)
    return existing if existing

    appointments = @client.fetch_schedule

    Schedule.transaction do
      schedule = Schedule.create!(date: @date)
      appointments.each do |appointment|
        appointment.schedule = schedule
        appointment.save  
      end
      schedule
    end
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    Schedule.find_for_date!(@date)
  end

  private

  # Rails' `uniqueness: true` on Schedule#date fires before the DB unique
  # index, so a concurrent-create race surfaces as RecordInvalid here rather
  # than RecordNotUnique. Both indicate "someone else already created it."
  def schedule_date_already_taken?(error)
    error.record.is_a?(Schedule) &&
      error.record.errors.details[:date].any? { |d| d[:error] == :taken }
  end
end
