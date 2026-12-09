// Only used when the operator opts into rule-specific notification routing.
local file = std.parseYaml(std.extVar('alerts'));
std.manifestYamlDoc(file {
  groups: [group {
    rules: [rule { notification_settings: { receiver: 'observability-webhook' } } for rule in group.rules],
  } for group in file.groups],
}) + '\n'
