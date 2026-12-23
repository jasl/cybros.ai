require "test_helper"

# The cursor-carrying convergence shells stay level-triggered and bounded: an
# idle pass sleeps until the next consolidated hygiene wake, while a full
# scanned window schedules exactly one continuation carrying the walk's cursor.
# Credential/session/recovery/device storage reaps run directly inside
# `Sweeps::HygieneJob` without per-table job wrappers.
class BoundedSweepJobsTest < ActiveJob::TestCase
  include ActiveSupport::Testing::ConstantStubbing

  ALL_JOBS = [
    Users::ConvergeJob,
    Executors::ConvergeJob,
  ].freeze

  test "idle sweeps enqueue no continuation" do
    ALL_JOBS.each do |job_class|
      assert_no_enqueued_jobs(only: job_class) do
        job_class.perform_now
      end
    end

    assert_no_enqueued_jobs(only: ALL_JOBS) do
      Sweeps::HygieneJob.perform_now
    end
  end

  test "a full agent-profile window enqueues one continuation carrying its cursor" do
    profile = create_agent_member(
      steward: users(:member), agent_identifier: "converge-job-probe"
    )

    assert_operator profile.id, :>, 0
    first_window_id = User.where(kind: :agent).order(:id).first.id
    stub_const(Users::ConvergeJob, :BATCH, 1) do
      assert_enqueued_jobs 1, only: Users::ConvergeJob do
        assert_enqueued_with(job: Users::ConvergeJob, args: [first_window_id]) do
          Users::ConvergeJob.perform_now
        end
      end
    end
  end

  test "a full executor window enqueues one continuation carrying its cursor" do
    first_window_id = Executor.where(status: :active).order(:id).first.id

    stub_const(Executors::ConvergeJob, :BATCH, 1) do
      assert_enqueued_jobs 1, only: Executors::ConvergeJob do
        assert_enqueued_with(
          job: Executors::ConvergeJob,
          args: [first_window_id, 0]
        ) do
          Executors::ConvergeJob.perform_now
        end
      end
    end
  end

  test "hygiene reap runs direct storage reaps and schedules continuations for multi-batch convergence" do
    identity = identities(:member)
    expired_session = create_browser_session(identity)
    expired_session.update_column(:expires_at, 1.hour.ago)
    sso_provider = accounts(:cybros).sso_providers.create!(
      protocol: "oidc", name: "Hygiene IdP", issuer: "https://idp.example.test",
      client_id: "hygiene-client", client_secret: "hygiene-secret"
    )
    expired_sso = sso_provider.sso_attempts.create!(
      purpose: "login", nonce: "hygiene-nonce",
      state_digest: SsoAttempt.digest("s"), browser_digest: SsoAttempt.digest("b"),
      provider_version: 1, redirect_uri: "https://nexus.example.test/sso/callback",
      expires_at: 1.minute.ago
    )

    Sweeps::HygieneJob.perform_now

    assert_not Session.exists?(expired_session.id)
    assert_not SsoAttempt.exists?(expired_sso.id)
  end

  test "every sweep entry is wired through the consolidated hygiene job" do
    production = recurring_schedule

    assert_equal "Sweeps::RecoveryJob", production.dig("kernel_recovery_sweep", "class")
    assert_equal "Sweeps::HygieneJob", production.dig("kernel_hygiene_reap", "class")
  end

  test "consolidated recovery and hygiene sweeps execute every step without reported errors and purge only aged unattached blobs" do
    orphan = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("stranded"), filename: "stranded.bin"
    )
    orphan.update_column(:created_at, 3.days.ago)

    fresh = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("staging"), filename: "staging.bin"
    )

    account = accounts(:cybros)
    DevModelLane.ensure_enabled!(account)
    inference_request = InferenceRequest.create!(
      account: account, workspace: workspaces(:shared), creating_user: users(:member),
      workload: "text_generation"
    )
    invocation = DevModelLane.create_invocation!(inference_request: inference_request)
    invocation.output_files.attach(
      io: StringIO.new("owned-output"), filename: "owned.png", content_type: "image/png"
    )
    owned = invocation.output_files.sole.blob
    owned.update_column(:created_at, 3.days.ago)

    assert_no_error_reported do
      perform_enqueued_jobs do
        Sweeps::RecoveryJob.perform_now
        Sweeps::HygieneJob.perform_now
      end
    end

    assert_not ActiveStorage::Blob.exists?(orphan.id)
    assert ActiveStorage::Blob.exists?(fresh.id)
    assert ActiveStorage::Blob.exists?(owned.id)
  end
end
