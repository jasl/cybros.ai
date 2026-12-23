require "minitest/autorun"
require "i18n"
require "yaml"

class LocaleCatalogsTest < Minitest::Test
  DIRECTORY = File.expand_path("../../config/locales", __dir__)
  MARKUP = %r{</?[a-z][^>]*>|&(?:\w+|#\w+);}i

  def test_english_and_simplified_chinese_catalogs_have_matching_keys_and_placeholders
    english = catalog_files("en")
    chinese = catalog_files("zh-CN")
    assert_empty english.values_at(*(english.keys - chinese.keys)), "Catalogs missing in zh-CN"
    assert_empty chinese.values_at(*(chinese.keys - english.keys)), "Catalogs missing in en"
    refute_empty english

    english_keys = {}
    chinese_keys = {}
    english.each do |name, english_file|
      chinese_file = chinese.fetch(name)
      source = entries(english_file, "en", english_keys)
      translated = entries(chinese_file, "zh-CN", chinese_keys)
      assert_empty source.keys - translated.keys, "Keys missing in #{chinese_file}"
      assert_empty translated.keys - source.keys, "Extra keys in #{chinese_file}"

      source.each do |key, value|
        translation = translated.fetch(key)
        location = "#{chinese_file}: #{key}"
        assert_equal value.class, translation.class, location
        if value in String
          refute_empty translation.strip, location
          assert_equal placeholders(value), placeholders(translation), location
          refute_match I18n.reserved_keys_pattern, translation, location
          assert_equal value.scan(MARKUP).sort, translation.scan(MARKUP).sort, location
        end
      end
    end
  end

  private

    def catalog_files(locale)
      Dir.glob(["**/#{locale}.yml", "**/*.#{locale}.yml"], base: DIRECTORY).to_h do |file|
        [file.delete_suffix("#{locale}.yml"), file]
      end
    end

    def entries(file, locale, owners)
      path = File.join(DIRECTORY, file)
      assert_unique_yaml_keys(Psych.parse_file(path).root, file)
      catalog = YAML.safe_load_file(path)
      assert_equal [locale], catalog.keys, file
      leaves = flatten(catalog.fetch(locale))

      leaves.each_key do |key|
        assert_nil owners[key], "#{file}: #{key} also defined in #{owners[key]}"
        owners[key] = file
      end
      leaves
    end

    def assert_unique_yaml_keys(node, file)
      if node in Psych::Nodes::Mapping
        keys = node.children.each_slice(2).map { |key, _value| key.value }
        assert_equal keys.uniq, keys, "#{file}: duplicate YAML key at line #{node.start_line + 1}"
      end
      node.children.to_a.each { |child| assert_unique_yaml_keys(child, file) }
    end

    def flatten(mapping, prefix = nil)
      mapping.each_with_object({}) do |(key, value), leaves|
        path = [prefix, key].compact.join(".")
        if value in Hash
          leaves.merge!(flatten(value, path))
        else
          leaves[path] = value
        end
      end
    end

    def placeholders(value)
      I18n.config.interpolation_patterns.flat_map { |pattern| value.scan(pattern).flatten }.compact.uniq.sort
    end
end
