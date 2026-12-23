require "test_helper"

class InvitationMailerTest < ActionMailer::TestCase
  test "acceptance renders the signed link into both parts" do
    invitation = accounts(:cybros).invitations.create!(
      inviter: users(:owner), email: "invited@example.com"
    )

    email = InvitationMailer.acceptance(invitation.public_id)

    assert_emails 1 do
      email.deliver_now
    end

    assert_equal ["invited@example.com"], email.to
    assert_equal I18n.t("invitation_mailer.acceptance.subject", brand: I18n.t("brand.name")), email.subject
    assert_match "http://example.com/join?token=", email.text_part.body.to_s
    assert_match CGI.escapeHTML("http://example.com/join?token="), email.html_part.body.to_s

    token = email.text_part.body.to_s[/join\?token=([^\s"&]+)/, 1]
    assert_equal invitation, Invitation.find_by_acceptance_token(CGI.unescape(token))

    I18n.with_locale(:"zh-CN") do
      localized = InvitationMailer.acceptance(invitation.public_id)
      html = Nokogiri::HTML(localized.html_part.body.decoded)
      assert_equal "zh-CN", html.at_css("html")["lang"]
      assert_equal ["接受邀请"], html.css("a").map(&:text)
      destination = URI.parse(html.at_css("a")["href"])
      assert_equal "/join", destination.path
      assert_equal invitation, Invitation.find_by_acceptance_token(URI.decode_www_form(destination.query).to_h.fetch("token"))
      assert_includes localized.text_part.body.decoded, destination.to_s
      assert_includes html.text, I18n.l(invitation.expires_at, format: :long)
    end
  end

  test "a job whose invitation is gone sends nothing" do
    assert_emails 0 do
      InvitationMailer.acceptance(SecureRandom.uuid_v7).deliver_now
    end
  end

  test "a job whose invitation has expired sends nothing" do
    invitation = accounts(:cybros).invitations.create!(
      inviter: users(:owner), email: "expired@example.com"
    )
    invitation.update!(expires_at: 1.second.ago)

    assert_emails 0 do
      InvitationMailer.acceptance(invitation.public_id).deliver_now
    end
  end

  test "a job running at the invitation expiry sends nothing" do
    freeze_time
    invitation = accounts(:cybros).invitations.create!(
      inviter: users(:owner), email: "expired@example.com"
    )
    travel_to invitation.expires_at

    assert_emails 0 do
      InvitationMailer.acceptance(invitation.public_id).deliver_now
    end
  end
end
