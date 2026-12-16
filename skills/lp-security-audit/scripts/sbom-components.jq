# Trivy CycloneDX SBOM -> advisories.sh inventory (component, OSV ecosystem, package, version).
.components[] | .purl // empty
| capture("^pkg:(?<t>[a-z]+)/(?<p>[^@?#]+)@(?<v>[^?#]+)") // empty
| {npm: "npm", pypi: "PyPI", golang: "Go", maven: "Maven", cargo: "crates.io", gem: "RubyGems",
   nuget: "NuGet", composer: "Packagist", pub: "Pub", hex: "Hex"}[.t] as $eco
| select($eco)
| (.p | gsub("%40"; "@") | gsub("%2[Ff]"; "/") | if $eco == "Maven" then sub("/"; ":") else . end) as $pkg
| [$pkg, $eco, $pkg, (.v | gsub("%2[Bb]"; "+"))] | @tsv
