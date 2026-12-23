require "test_helper"

class AvailableLocalesTest < ActiveSupport::TestCase
  test "the console supports English and Simplified Chinese" do
    assert_equal %i[en zh-CN], I18n.available_locales
    assert_equal :en, I18n.default_locale
  end
end
