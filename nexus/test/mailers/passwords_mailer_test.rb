require "test_helper"

class PasswordsMailerTest < ActionMailer::TestCase
  test "reset renders the identity's current reset token into both parts" do
    identity = identities(:member)
    email = PasswordsMailer.reset(identity)

    assert_emails 1 do
      email.deliver_now
    end

    assert_equal ["member@example.com"], email.to
    assert_equal I18n.t("passwords_mailer.reset.subject"), email.subject

    token = identity.password_reset_token
    # The token derives from the current password state; both parts carry the
    # reset URL with the token in the filtered token query parameter.
    assert_match "http://example.com/passwords/", email.text_part.body.to_s
    assert_match "http://example.com/passwords/", email.html_part.body.to_s
    assert_equal identity, Identity.find_by_password_reset_token(token)

    delivered_token = email.text_part.body.to_s[/passwords\/edit\?token=([^\s"&]+)/, 1]
    assert_equal identity,
      Identity.find_by_password_reset_token(CGI.unescape(delivered_token))

    freeze_time do
      I18n.with_locale(:"zh-CN") do
        localized = PasswordsMailer.reset(identity)
        html = Nokogiri::HTML(localized.html_part.body.decoded)
        assert_equal "zh-CN", html.at_css("html")["lang"]
        assert_equal ["重置你的密码"], html.css("a").map(&:text)
        destination = URI.parse(html.at_css("a")["href"])
        assert_equal "/passwords/edit", destination.path
        assert_equal identity, Identity.find_by_password_reset_token(URI.decode_www_form(destination.query).to_h.fetch("token"))
        assert_includes localized.text_part.body.decoded, destination.to_s
      end
    end
  end
end
