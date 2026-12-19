lib = File.expand_path("lib", __dir__)
$LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
require "metanorma/bipm/version"

Gem::Specification.new do |spec|
  spec.name          = "metanorma-bipm"
  spec.version       = Metanorma::Bipm::VERSION
  spec.authors       = ["Ribose Inc."]
  spec.email         = ["open.source@ribose.com"]

  spec.summary       = "metanorma-bipm lets you write BIPM standards " \
                       "in Metanorma."
  spec.description   = <<~DESCRIPTION
    metanorma-vg lets you write Bureau International de Poids et Mesures (BIPM) standards in Metanorma syntax.

    This gem is in active development.
  DESCRIPTION

  spec.homepage      = "https://github.com/metanorma/metanorma-bipm"
  spec.license       = "BSD-2-Clause"

  spec.files         = `git ls-files -z`.split("\x0").reject do |f|
    f.match(%r{^(test|spec|features|bin|.github)/}) \
    || f.match(%r{Rakefile|bin/rspec})
  end
  spec.bindir        = "exe"
  spec.executables   = spec.files.grep(%r{^exe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]
  spec.required_ruby_version = Gem::Requirement.new(">= 3.3.0")

  spec.add_dependency "asciidoctor"
  spec.add_dependency "metanorma", "~> 3.5.54"
  spec.add_dependency "metanorma-plugin-glossarist", "~> 0.5"
  spec.add_dependency "metanorma-plugin-lutaml", "~> 0.7", ">= 0.7.74"
  spec.add_dependency "metanorma-plugin-plantuml", "~> 1.0.0"
  spec.add_dependency "lutaml", "~> 0.12.20"
  spec.add_dependency "metanorma-document", "~> 0.5.15"
  spec.add_dependency "metanorma-jcgm", "~> 0.1.0"
  spec.add_dependency "plurimath", "~> 0.12"
  spec.add_dependency "relaton", "~> 3.1.30", ">= 3.1.52"

  spec.add_development_dependency "canon", "~> 0.3"
  spec.add_development_dependency "debug"
  spec.add_development_dependency "guard", "~> 2.14"
  spec.add_development_dependency "guard-rspec", "~> 4.7"
  spec.add_development_dependency "openssl"
  spec.add_development_dependency "rake", "~> 13.0"
  spec.add_development_dependency "rspec", "~> 3.6"
  spec.add_development_dependency "rubocop", "~> 1"
  spec.add_development_dependency "rubocop-performance"
  spec.add_development_dependency "sassc-embedded", "~> 1"
  spec.add_development_dependency "simplecov", "~> 0.15"
  spec.add_development_dependency "timecop", "~> 0.9"
  spec.add_development_dependency "webmock"
end
