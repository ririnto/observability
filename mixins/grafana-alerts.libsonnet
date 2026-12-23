local titleCaseQualifier(value) =
  local tokens = std.split(std.join('', [
    if std.member('abcdefghijklmnopqrstuvwxyz0123456789', std.asciiLower(character)) then character else ' '
    for character in std.stringChars(value)
  ]), ' ');
  std.join('', [
    std.asciiUpper(token[0]) + std.asciiLower(token[1:])
    for token in tokens
    if token != ''
  ]);

function(groups, folder, overrides={})
  local names = [rule.alert for group in groups for rule in group.rules];
  {
    apiVersion: 1,
    groups: [
      {
        orgId: 1,
        name: group.name,
        folder: folder,
        interval: group.interval,
        rules: [
          local labels = std.get(rule, 'labels', {});
          local annotations = std.get(rule, 'annotations', {});
          local override = std.get(overrides, rule.alert, {});
          local qualifiers = [
            titleCaseQualifier(labels[key])
            for key in std.objectFields(labels)
            if key != 'owner' && (
              key != 'severity' || (
                labels[key] != 'warning' && !std.endsWith(std.asciiLower(rule.alert), std.asciiLower(labels[key]))
              )
            )
          ];
          local settings = {
            uid: std.get(override, 'uidStem', rule.alert) + std.join('', qualifiers),
            title: rule.alert + (
              if std.count(names, rule.alert) == 1 then ''
              else ' (%s)' % std.join(', ', [key + '=' + labels[key] for key in std.objectFields(labels) if key != 'owner'])
            ),
            query: rule.expr,
            math: 'is_null($A) == 0',
          } + override;
          assert !std.objectHas(rule, 'keep_firing_for') : rule.alert + ' uses keep_firing_for, which Grafana 10.0.2 cannot provision';
          {
            uid: settings.uid,
            [if 'panel' in settings then 'dashboardUid']: settings.panel.dashboard,
            [if 'panel' in settings then 'panelId']: settings.panel.id,
            title: settings.title,
            condition: 'B',
            noDataState: 'OK',
            execErrState: 'Error',
            'for': std.get(rule, 'for', '0s'),
            isPaused: true,
            labels: labels { owner: 'grafana', prometheus_alertname: rule.alert },
            annotations: {
              [key]: std.strReplace(annotations[key], '$value', '$values.A.Value')
              for key in std.objectFields(annotations)
            },
            data: [
              {
                refId: 'A',
                datasourceUid: 'prometheus',
                relativeTimeRange: { from: 300, to: 0 },
                model: { refId: 'A', expr: settings.query, instant: true, range: false },
              },
              {
                refId: 'B',
                datasourceUid: '__expr__',
                relativeTimeRange: { from: 0, to: 0 },
                model: { refId: 'B', type: 'math', expression: settings.math },
              },
            ],
          }
          for rule in group.rules
        ],
      }
      for group in groups
    ],
  }
