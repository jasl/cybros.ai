require "test_helper"
require "nokogiri"

class PaginationHelperTest < ActionView::TestCase
  PAGY_REQUEST = Data.define(:base_url, :path, :params)
    .new("http://www.example.com", "/widgets", {}.freeze)
    .freeze

  test "renders a middle page with navigable page numbers and distinct gaps" do
    navigation = parse_navigation(build_pagy(count: 1_000, page: 50))

    nav = navigation.at_css("nav[aria-label='Result pages']")
    assert nav
    assert_direction_link nav, rel: "prev", label: "Previous", href: "/widgets?page=49"
    assert_direction_link nav, rel: "next", label: "Next", href: "/widgets?page=51"

    current = nav.at_css("span[aria-current='page']:not([aria-disabled])")
    assert_equal "50", current.text
    assert_nil current["href"]
    assert_equal 2, nav.css("span[role='separator']").size
    assert_equal ["1", "49", "51", "100"], nav.css("a[href]:not([rel])").map(&:text)
  end

  test "labels the compact pagination links in the current locale" do
    I18n.with_locale(:"zh-CN") do
      navigation = parse_navigation(build_pagy(count: 30, page: 2))
      assert_equal "上一页", navigation.at_css("a[rel='prev']").text
      assert_equal "下一页", navigation.at_css("a[rel='next']").text
    end
  end

  test "renders the first page with disabled previous and linked next controls" do
    navigation = parse_navigation(build_pagy(count: 1_000, page: 1))

    assert_disabled_direction navigation, label: "Previous"
    assert_direction_link navigation, rel: "next", label: "Next", href: "/widgets?page=2"
    assert_current_page navigation, page: "1"
    assert_equal 1, navigation.css("span[role='separator']").size
  end

  test "renders the last page with linked previous and disabled next controls" do
    navigation = parse_navigation(build_pagy(count: 1_000, page: 100))

    assert_direction_link navigation, rel: "prev", label: "Previous", href: "/widgets?page=99"
    assert_disabled_direction navigation, label: "Next"
    assert_current_page navigation, page: "100"
    assert_equal 1, navigation.css("span[role='separator']").size
  end

  test "renders nothing for a single page" do
    assert_nil pagination_nav(build_pagy(count: 5, page: 1), aria_label: "Widgets pages")
  end

  test "renders a return link from a page beyond a single-page result" do
    navigation = parse_navigation(build_pagy(count: 5, page: 2))

    assert_direction_link navigation, rel: "prev", label: "Previous", href: "/widgets?page=1"
  end

  private

    def build_pagy(count:, page:)
      Pagy::Offset.new(count: count, page: page, limit: 10, request: PAGY_REQUEST)
    end

    def parse_navigation(pagy)
      Nokogiri::HTML5.fragment(pagination_nav(pagy, aria_label: "Result pages"))
    end

    def assert_direction_link(navigation, rel:, label:, href:)
      link = navigation.at_css("a[rel='#{rel}'][aria-label='#{label}']")
      assert link
      assert_equal href, link["href"]
    end

    def assert_disabled_direction(navigation, label:)
      link = navigation.at_css("a[role='link'][aria-disabled='true'][aria-label='#{label}']")
      assert link
      assert_nil link["href"]
    end

    def assert_current_page(navigation, page:)
      current = navigation.at_css("span[aria-current='page']:not([aria-disabled])")
      assert_equal page, current.text
      assert_nil current["href"]
    end
end
