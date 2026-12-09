function(name, expr, wait, summary, description) {
  alert: name,
  expr: expr,
  'for': wait,
  labels: { severity: 'warning', owner: 'prometheus' },
  annotations: { summary: summary, description: description },
}
