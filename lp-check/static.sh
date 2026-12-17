# shellcheck shell=bash
# Static rules: checks rendered objects against policies/<cluster>/tenant-rules.json.
# Sourced by lp-check.

# shellcheck disable=SC2016
LP_STATIC_JQ='
def group: .apiVersion | if contains("/") then split("/")[0] else "" end;
def finding($level; $msg; $src; $doc):
  {level: $level, object: "\(.kind)/\(.metadata.name // "")", namespace: (.metadata.namespace // ""),
   message: $msg, source: $src, doc: $doc};
def isroute: group == "gateway.networking.k8s.io" and .kind == "HTTPRoute";
def podspecs: [.spec?, .spec?.template?.spec?, .spec?.jobTemplate?.spec?.template?.spec?]
  | map(select(type == "object" and has("containers")));
def qty:
  if type == "number" then .
  else (tostring | capture("^(?<n>[0-9.eE+-]+?)(?<s>m|k|Ki|Mi|Gi|Ti|Pi|Ei|M|G|T|P|E)?$") // error("bad quantity: \(.)"))
    | (.n | tonumber) * {"": 1, m: 0.001, k: 1e3, M: 1e6, G: 1e9, T: 1e12, P: 1e15, E: 1e18,
        Ki: 1024, Mi: 1048576, Gi: 1073741824, Ti: 1099511627776, Pi: 1125899906842624,
        Ei: 1152921504606846976}[.s // ""]
  end;
def ctr($r; $def): (.resources.limits[$r]? // $def[$r] // 0) | qty;
# a pod needs the larger of its containers and native sidecars (restartPolicy Always) together and its biggest init container
def podlimit($r; $def): [([.containers[]?, (.initContainers[]? | select(.restartPolicy == "Always")) | ctr($r; $def)] | add // 0),
  ([.initContainers[]? | select(.restartPolicy != "Always") | ctr($r; $def)] | max // 0)] | max;
def fmt($k): if ($k | test("memory|storage")) then "\(. / 1073741824 * 100 | round / 100)Gi" else "\(. * 1000 | round / 1000)" end;

$cfg.tenant as $t
| ($rules.destination.namespace | gsub("<tenant>"; $t)) as $nspat
| def nsok: if ($nspat | endswith("*")) then startswith($nspat | rtrimstr("*")) and length > ($nspat | length) - 1
            else . == $nspat end;
# Argo CD objects are checked by their own rules
[.[] | select(group != "argoproj.io")] as $objs
| [.[] | select(group == "argoproj.io")] as $argo
| [$argo[] | select(.kind == "Application")] as $apps
| ($rules.project | gsub("<tenant>"; $t)) as $project
| ($rules.applicationNamespace | gsub("<tenant>"; $t)) as $appns
| (
  # app-kind
  ($argo[] | select(.kind != "Application")
    | finding("FAIL"; "\(.kind) is not available for tenants, use Applications (by hand or through a root Application)"; "app-kind"; "deploying-apps.md")),
  ($apps[] | . as $a | (
    # app-project
    (select(.spec.project != $project)
      | finding("FAIL"; "project \(.spec.project // "unset") must be \($project)"; "app-project"; "deploying-apps.md")),
    # app-namespace
    (select(.metadata.namespace != $appns)
      | finding("FAIL"; "Applications must be in namespace \($appns), not \(.metadata.namespace // "unset")"; "app-namespace"; "deploying-apps.md")),
    # app-destination
    # a root Application (app of apps) deploys Applications into $appns
    (.spec.destination // {} | select(.server != $rules.destination.server or ((.namespace // "") | nsok or . == $appns | not))
      | $a | finding("FAIL"; "destination \(.spec.destination // {} | tojson) must be server \($rules.destination.server) with a namespace \($nspat) or \($appns)";
          "app-destination"; "deploying-apps.md")),
    # tenant-applications
    (select(has("operation") or has("status"))
      | finding("FAIL"; "Applications from Git may not set operation or status, start syncs with automated or through Argo CD";
          "tenant-applications"; "deploying-apps.md")),
    # app-source
    ((.spec.sources // [.spec.source // empty]) as $srcs
      | if $srcs == [] then finding("FAIL"; "Application has no source"; "app-source"; "deploying-apps.md")
        else range($srcs | length) as $i | $srcs[$i] | (.repoURL // "") as $u | "source \($i + 1) \($u)" as $s
          | if ($u | startswith("oci://")) then
              $a | finding("FAIL"; "\($s): OCI sources are not allowed, use a Git repo"; "app-source"; "deploying-apps.md")
            elif $cfg.repos != [] and (IN($cfg.repos[]; $u) | not) then
              $a | finding("FAIL"; "\($s): repo is not one of your repos \($cfg.repos) (exact URL as in the AppProject)"; "app-source"; "deploying-apps.md")
            else empty end
        end)
  )),
  # app-count
  (($rules.maxApplications | tonumber) as $max | select(($apps | length) > $max)
    | {level: "FAIL", object: "Application", namespace: $appns, message: "\($apps | length) Applications, the limit is \($max)",
       source: "app-count", doc: "limits.md"}),
  (select($cfg.repos == [] and $apps != [])
    | {level: "WARN", object: "Application", namespace: $appns,
       message: "no repos configured (--repo or repos in launchpad.yaml), source repos not checked", source: "app-source", doc: "deploying-apps.md"}),

  ($objs[] | . as $o | (
    # kinds
    (select(any($rules.namespaceResourceBlacklist[]; .group == ($o | group) and (.kind == "*" or .kind == $o.kind)))
      | finding("FAIL"; "\(if group == "" then "core" else group end) \(.kind) is reserved for the platform";
          "kinds"; "workload-requirements.md")),
    # service-type
    (select(group == "" and .kind == "Service")
      | select((.spec.type // "ClusterIP") != "ClusterIP" or ((.spec.externalIPs // []) | length > 0))
      | finding("FAIL"; "Services must be of type ClusterIP without externalIPs (type \(.spec.type // "ClusterIP"), externalIPs \(.spec.externalIPs // []))";
          "service-type"; "exposing-apps.md")),
    # priority-class
    (podspecs[] | .priorityClassName // empty | select(IN($rules.priorityClasses.allowed[]) | not) as $pc
      | $o | finding("FAIL"; "priorityClassName \($pc) is not allowed, use \($rules.priorityClasses.allowed | join(", ")) or leave it unset";
          "priority-class"; "workload-requirements.md")),
    # route-host
    (select(isroute and $cfg.appDomain != "") | ".\($t).\($cfg.appDomain)" as $suffix
      | .spec.hostnames[]?
      | select(IN($cfg.domains[]) or (endswith($suffix) and (rtrimstr($suffix) | test("^[a-z0-9-]+$"))) | not) as $h
      | $o | finding("FAIL"; "hostname \($h) is neither <name>\($suffix) nor one of your domains \($cfg.domains)";
          "route-host"; "exposing-apps.md")),
    # route-parent
    (select(isroute) | {group: "gateway.networking.k8s.io", kind: "ListenerSet", name: $t, namespace: "gateway"} as $want
      | if (.spec.parentRefs // []) == [] then finding("FAIL"; "HTTPRoute has no parentRefs, use \($want)"; "route-parent"; "exposing-apps.md")
        else .spec.parentRefs[]
          | select({group: (.group // "gateway.networking.k8s.io"), kind: (.kind // "Gateway"), name: .name,
                    namespace: (.namespace // $o.metadata.namespace)} != $want) as $p
          | $o | finding("FAIL"; "parentRef \($p) must be \($want)"; "route-parent"; "exposing-apps.md")
        end),
    # app-destination
    ((if group == "" and .kind == "Namespace" then .metadata.name else .metadata.namespace end) // empty
      | select(nsok | not) as $ns
      | $o | finding("FAIL"; "namespace \($ns) is not one of your namespaces (\($nspat))"; "app-destination"; "deploying-apps.md"))
  )),
  # route-host without an app domain
  (if $cfg.appDomain == "" and any($objs[]; isroute) then
    {level: "WARN", object: "HTTPRoute", namespace: "", message: "app domain unset (--app-domain or appDomain in launchpad.yaml), route hostnames not checked",
     source: "route-host", doc: "exposing-apps.md"}
   else empty end),
  # quota-estimate
  # shortcut: estimate per run, not tenant-wide; the real quota counts every app of the tenant
  (($rules.limitRange.limits // [] | map(select(.type == "Container"))[0].default // {}) as $def
    | [$objs[] | . as $o | podspecs[] as $ps
        | (first($objs[] | select(.kind == "HorizontalPodAutoscaler" and .metadata.namespace == $o.metadata.namespace
            and .spec.scaleTargetRef.kind == $o.kind and .spec.scaleTargetRef.name == $o.metadata.name) | .spec.maxReplicas)
           // (if $o.kind == "Job" then $o.spec.parallelism elif $o.kind == "CronJob" then $o.spec.jobTemplate.spec.parallelism
               elif $o.kind == "Pod" then 1 else $o.spec.replicas end) // 1) as $n
        | {pods: $n, "limits.cpu": ($n * ($ps | podlimit("cpu"; $def))), "limits.memory": ($n * ($ps | podlimit("memory"; $def))),
           "requests.storage": ($n * ([$o.spec.volumeClaimTemplates[]?.spec.resources.requests.storage | qty] | add // 0)),
           persistentvolumeclaims: ($n * ($o.spec.volumeClaimTemplates // [] | length))}]
    + [$objs[] | select(group == "" and .kind == "PersistentVolumeClaim") | {"requests.storage": (.spec.resources.requests.storage // 0 | qty)}]
    # shortcut: plural = lowercase kind + "s", right for every kind the quota counts today
    # bare Pods are already counted as pods above
    + [$objs[] | select((group == "" and .kind == "Pod") | not) | ((.kind | ascii_downcase) + "s") as $pl | group as $g
        | {(if $g == "" then $pl else "count/\($pl).\($g)" end): 1}]
    | reduce (.[] | to_entries[]) as $e ({}; .[$e.key] += $e.value) as $use
    | $rules.quota | to_entries[] | .key as $k | select($use[$k] != null and $use[$k] > (.value | qty))
    | {level: "WARN", object: "ResourceQuota", namespace: "tenant",
       message: "\($k): these inputs alone need about \($use[$k] | fmt($k)), the tenant quota is \(.value)",
       source: "quota-estimate", doc: "limits.md"})
)
'

# static_checks OBJECTS_JSON RULES_JSON CONFIG_JSON -> findings as JSON lines
static_checks() {
  jq -c --argjson rules "$2" --argjson cfg "$3" "$LP_STATIC_JQ" <<<"$1"
}
