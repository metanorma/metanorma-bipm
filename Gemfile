Encoding.default_external = Encoding::UTF_8
Encoding.default_internal = Encoding::UTF_8

source "https://rubygems.org"
gem "pubid", "~> 2.0" # relaton 3 pairs with pubid 2
gem "metanorma-standoc", "~> 3.5.42"
gem "metanorma-utils", "~> 2.0" # Metanorma::Utils::GcBudget API
gem "metanorma-plugin-lutaml", github: "metanorma/metanorma-plugin-lutaml", branch: "main" # LutamlDataPreprocessor, unreleased
gem "metanorma-iso", github: "metanorma/metanorma-iso", branch: "main" # CitationStyle port, unreleased
gem "metanorma-document", "~> 0.5.15"
gem "isodoc", github: "metanorma/isodoc", branch: "main" # TEMPORARY: index bucket fold (metanorma/isodoc#1001), unreleased
gem "metanorma-core", github: "metanorma/metanorma-core", branch: "main" # TEMPORARY audit chain (flavor root naming)
git_source(:github) { |repo| "https://github.com/#{repo}" }

gemspec

eval_gemfile("Gemfile.devel") rescue nil

gem "relaton", "~> 3.1.8"

# kaleidl loads the LADL label-style profile carried as data under lib/
# (metanorma-document#215 item 5); dev-bundle test dependency only
gem "kaleidl", "~> 0.1"
