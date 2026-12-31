require "metanorma-core"
require "metanorma/bipm"
require "metanorma/bipm/version"
require "metanorma/bipm/presentation"


if defined? Metanorma::Registry
  require_relative "metanorma/bipm"
  Metanorma::Registry.instance.register(Metanorma::Bipm::Processor)
end
