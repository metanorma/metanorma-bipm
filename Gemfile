Encoding.default_external = Encoding::UTF_8
Encoding.default_internal = Encoding::UTF_8

source "https://rubygems.org"
git_source(:github) { |repo| "https://github.com/#{repo}" }

gemspec

gem "metanorma-jcgm", github: "metanorma/metanorma-jcgm", branch: "main"
gem "metanorma-plugin-lutaml", github: "metanorma/metanorma-plugin-lutaml", branch: "main"
gem "kaleidl", "~> 0.1"

group :development, :test do
  gem "sassc-embedded", "~> 1"
end

eval_gemfile("Gemfile.devel") rescue nil
