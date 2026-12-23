local grafonnet = import 'github.com/grafana/grafonnet/gen/grafonnet-v10.0.0/main.libsonnet';

grafonnet {
  panel+: {
    table+: {
      options+: {
        footer+: {
          withReducerMixin(reducers):: { options+: { footer+: { reducer+: reducers } } },
        },
      },
    },
  },
  util+: {
    grid+: {
      // Grafonnet 10 lays out only the panels passed directly to wrapPanels.
      wrapPanels(panels)::
        super.wrapPanels(std.flattenArrays([
          if panel.type == 'row' && !std.get(panel, 'collapsed', false) then
            [panel { panels: [] }] + std.get(panel, 'panels', [])
          else [panel]
          for panel in panels
        ])),
    },
  },
}
