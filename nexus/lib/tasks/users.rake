# Deployment-local physical removal of terminally erased users. These tasks
# run only on the installation host; the admin erasure surface stays
# tombstone-only.
namespace :users do
  desc "Physically remove users whose erased_at tombstone is set; users still referenced by historical work are skipped"
  task collect_erased: :environment do
    result = Users::CollectErased.call
    puts "Collected: #{result.collected}"
    puts "Pending (still referenced by historical work): #{result.pending}"
    if result.pending.positive?
      User.where.not(erased_at: nil).order(:id).pluck(:public_id).each do |public_id|
        puts "  #{public_id}"
      end
    end
  end
end
