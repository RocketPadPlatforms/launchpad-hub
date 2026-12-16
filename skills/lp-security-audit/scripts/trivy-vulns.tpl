{{- range . }}{{- $target := .Target }}{{- range .Vulnerabilities }}
{{ .Severity }}	{{ .VulnerabilityID }}	{{ .PkgName }}	{{ .InstalledVersion }}	{{ .FixedVersion }}	{{ .Status }}	{{ $target }}
{{- end }}{{- end }}
