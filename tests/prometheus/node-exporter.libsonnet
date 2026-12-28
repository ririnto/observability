local fixture = import 'fixture.libsonnet';
local ruleCase = fixture.buildRuleCase(['../../rendered/node-exporter-recording-rules.yaml', '../../rendered/node-exporter-alert-rules.yaml']);

ruleCase('declining filesystem space and inodes fire after one hour and clear when reclaimed', [
  ['node_filesystem_avail_bytes{' + fixture.job('node-exporter') + ',instance="fixture",device="sda",mountpoint="/data",fstype="ext4"}', '180-1x61 600'],
  ['node_filesystem_size_bytes{' + fixture.job('node-exporter') + ',instance="fixture",device="sda",mountpoint="/data",fstype="ext4"}', '1000+0x62'],
  ['node_filesystem_files_free{' + fixture.job('node-exporter') + ',instance="fixture",device="sda",mountpoint="/data",fstype="ext4"}', '180-1x61 600'],
  ['node_filesystem_files{' + fixture.job('node-exporter') + ',instance="fixture",device="sda",mountpoint="/data",fstype="ext4"}', '1000+0x62'],
  ['node_filesystem_readonly{' + fixture.job('node-exporter') + ',instance="fixture",device="sda",mountpoint="/data",fstype="ext4"}', '0+0x62'],
  ['node_filesystem_avail_bytes{' + fixture.job('node-exporter') + ',instance="fixture",device="sdb",mountpoint="/backup",fstype="ext4"}', '300-1x61 600'],
  ['node_filesystem_size_bytes{' + fixture.job('node-exporter') + ',instance="fixture",device="sdb",mountpoint="/backup",fstype="ext4"}', '1000+0x62'],
  ['node_filesystem_files_free{' + fixture.job('node-exporter') + ',instance="fixture",device="sdb",mountpoint="/backup",fstype="ext4"}', '300-1x61 600'],
  ['node_filesystem_files{' + fixture.job('node-exporter') + ',instance="fixture",device="sdb",mountpoint="/backup",fstype="ext4"}', '1000+0x62'],
  ['node_filesystem_readonly{' + fixture.job('node-exporter') + ',instance="fixture",device="sdb",mountpoint="/backup",fstype="ext4"}', '0+0x62'],
], [
  fixture.alert('NodeFilesystemSpaceFillingUp', '60m'),
  fixture.alert('NodeFilesystemFilesFillingUp', '60m'),
  fixture.alert('NodeFilesystemSpaceFillingUp', '61m', [
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', device: 'sda', mountpoint: '/data', fstype: 'ext4', severity: 'warning' }, 'Filesystem is predicted to run out of space within the next 24 hours.', 'Filesystem on sda, mounted on /data, at fixture has only 11.90% available space left and is filling up.'),
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', device: 'sda', mountpoint: '/data', fstype: 'ext4', severity: 'critical' }, 'Filesystem is predicted to run out of space within the next 4 hours.', 'Filesystem on sda, mounted on /data, at fixture has only 11.90% available space left and is filling up fast.'),
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', device: 'sdb', mountpoint: '/backup', fstype: 'ext4', severity: 'warning' }, 'Filesystem is predicted to run out of space within the next 24 hours.', 'Filesystem on sdb, mounted on /backup, at fixture has only 23.90% available space left and is filling up.'),
  ]),
  fixture.alert('NodeFilesystemFilesFillingUp', '61m', [
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', device: 'sda', mountpoint: '/data', fstype: 'ext4', severity: 'warning' }, 'Filesystem is predicted to run out of inodes within the next 24 hours.', 'Filesystem on sda, mounted on /data, at fixture has only 11.90% available inodes left and is filling up.'),
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', device: 'sda', mountpoint: '/data', fstype: 'ext4', severity: 'critical' }, 'Filesystem is predicted to run out of inodes within the next 4 hours.', 'Filesystem on sda, mounted on /data, at fixture has only 11.90% available inodes left and is filling up fast.'),
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', device: 'sdb', mountpoint: '/backup', fstype: 'ext4', severity: 'warning' }, 'Filesystem is predicted to run out of inodes within the next 24 hours.', 'Filesystem on sdb, mounted on /backup, at fixture has only 23.90% available inodes left and is filling up.'),
  ]),
  fixture.alert('NodeFilesystemSpaceFillingUp', '62m'),
  fixture.alert('NodeFilesystemFilesFillingUp', '62m'),
]) +

ruleCase('low space and inodes fire on writable filesystems and clear on recovery', [
  ['node_filesystem_avail_bytes{' + fixture.job('node-exporter') + ',instance="fixture",device="sda",mountpoint="/data",fstype="ext4"}', '20+0x60 60'],
  ['node_filesystem_size_bytes{' + fixture.job('node-exporter') + ',instance="fixture",device="sda",mountpoint="/data",fstype="ext4"}', '1000+0x61'],
  ['node_filesystem_files_free{' + fixture.job('node-exporter') + ',instance="fixture",device="sda",mountpoint="/data",fstype="ext4"}', '20+0x60 60'],
  ['node_filesystem_files{' + fixture.job('node-exporter') + ',instance="fixture",device="sda",mountpoint="/data",fstype="ext4"}', '1000+0x61'],
  ['node_filesystem_readonly{' + fixture.job('node-exporter') + ',instance="fixture",device="sda",mountpoint="/data",fstype="ext4"}', '0+0x61'],
  ['node_filesystem_avail_bytes{' + fixture.job('node-exporter') + ',instance="fixture",device="sdb",mountpoint="/backup",fstype="ext4"}', '10+0x61'],
  ['node_filesystem_size_bytes{' + fixture.job('node-exporter') + ',instance="fixture",device="sdb",mountpoint="/backup",fstype="ext4"}', '1000+0x61'],
  ['node_filesystem_files_free{' + fixture.job('node-exporter') + ',instance="fixture",device="sdb",mountpoint="/backup",fstype="ext4"}', '10+0x61'],
  ['node_filesystem_files{' + fixture.job('node-exporter') + ',instance="fixture",device="sdb",mountpoint="/backup",fstype="ext4"}', '1000+0x61'],
  ['node_filesystem_readonly{' + fixture.job('node-exporter') + ',instance="fixture",device="sdb",mountpoint="/backup",fstype="ext4"}', '1+0x61'],
], [
  fixture.alert('NodeFilesystemAlmostOutOfSpace', '29m'),
  fixture.alert('NodeFilesystemAlmostOutOfSpace', '30m', [
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', device: 'sda', mountpoint: '/data', fstype: 'ext4', severity: 'warning' }, 'Filesystem has less than 5% space left.', 'Filesystem on sda, mounted on /data, at fixture has only 2.00% available space left.'),
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', device: 'sda', mountpoint: '/data', fstype: 'ext4', severity: 'critical' }, 'Filesystem has less than 3% space left.', 'Filesystem on sda, mounted on /data, at fixture has only 2.00% available space left.'),
  ]),
  fixture.alert('NodeFilesystemAlmostOutOfFiles', '59m'),
  fixture.alert('NodeFilesystemAlmostOutOfFiles', '60m', [
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', device: 'sda', mountpoint: '/data', fstype: 'ext4', severity: 'warning' }, 'Filesystem has less than 5% inodes left.', 'Filesystem on sda, mounted on /data, at fixture has only 2.00% available inodes left.'),
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', device: 'sda', mountpoint: '/data', fstype: 'ext4', severity: 'critical' }, 'Filesystem has less than 3% inodes left.', 'Filesystem on sda, mounted on /data, at fixture has only 2.00% available inodes left.'),
  ]),
  fixture.alert('NodeFilesystemAlmostOutOfSpace', '61m'),
  fixture.alert('NodeFilesystemAlmostOutOfFiles', '61m'),
]) +

ruleCase('network error ratios above one percent fire after one hour', [
  ['node_network_receive_errs_total{' + fixture.job('node-exporter') + ',instance="fixture",device="eth0"}', '0+2x61 122'],
  ['node_network_receive_packets_total{' + fixture.job('node-exporter') + ',instance="fixture",device="eth0"}', '0+100x62'],
  ['node_network_transmit_errs_total{' + fixture.job('node-exporter') + ',instance="fixture",device="eth0"}', '0+2x61 122'],
  ['node_network_transmit_packets_total{' + fixture.job('node-exporter') + ',instance="fixture",device="eth0"}', '0+100x62'],
], [
  fixture.alert('NodeNetworkReceiveErrs', '60m'),
  fixture.alert('NodeNetworkTransmitErrs', '60m'),
  fixture.alert('NodeNetworkReceiveErrs', '61m', [fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', device: 'eth0', severity: 'warning' }, 'Network interface is reporting many receive errors.', 'fixture interface eth0 had a receive error ratio of 2% over the last two minutes.')]),
  fixture.alert('NodeNetworkTransmitErrs', '61m', [fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', device: 'eth0', severity: 'warning' }, 'Network interface is reporting many transmit errors.', 'fixture interface eth0 had a transmit error ratio of 2% over the last two minutes.')]),
  fixture.alert('NodeNetworkReceiveErrs', '62m'),
  fixture.alert('NodeNetworkTransmitErrs', '62m'),
]) +

ruleCase('conntrack fires immediately above 75 percent and clears at the threshold', [
  ['node_nf_conntrack_entries{' + fixture.job('node-exporter') + ',instance="fixture"}', '80 75'],
  ['node_nf_conntrack_entries_limit{' + fixture.job('node-exporter') + ',instance="fixture"}', '100 100'],
], [
  fixture.alert('NodeHighNumberConntrackEntriesUsed', '0m', [fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'warning' }, 'Number of conntrack are getting close to the limit.', 'fixture 80% of conntrack entries are used.')]),
  fixture.alert('NodeHighNumberConntrackEntriesUsed', '1m'),
]) +

ruleCase('clock skew fires for a growing offset in either direction and clears when it shrinks', [
  ['node_timex_offset_seconds{' + fixture.job('node-exporter') + ',instance="fixture"}', '0.06+0.001x11 0.02'],
  ['node_timex_offset_seconds{' + fixture.job('node-exporter') + ',instance="behind"}', '-0.06-0.001x11 -0.02'],
  ['node_timex_offset_seconds{' + fixture.job('node-exporter') + ',instance="correcting"}', '0.08-0.001x12'],
  ['node_timex_offset_seconds{' + fixture.job('unrelated') + ',instance="other-job"}', '0.06+0.001x12'],
], [
  fixture.alert('NodeClockSkewDetected', '10m'),
  fixture.alert('NodeClockSkewDetected', '11m', [
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'warning' }, 'Clock skew detected.', 'Clock at fixture is out of sync by more than 0.05s. Ensure NTP is configured correctly on this host.'),
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'behind', severity: 'warning' }, 'Clock skew detected.', 'Clock at behind is out of sync by more than 0.05s. Ensure NTP is configured correctly on this host.'),
  ]),
  fixture.alert('NodeClockSkewDetected', '12m'),
]) +

ruleCase('an unsynchronised clock with high maximum error fires with a zero-valued sample', [
  ['node_timex_sync_status{' + fixture.job('node-exporter') + ',instance="fixture"}', '0+0x10 1+0x5'],
  ['node_timex_maxerror_seconds{' + fixture.job('node-exporter') + ',instance="fixture"}', '16+0x16'],
  ['node_timex_sync_status{' + fixture.job('node-exporter') + ',instance="low-error"}', '0+0x16'],
  ['node_timex_maxerror_seconds{' + fixture.job('node-exporter') + ',instance="low-error"}', '15+0x16'],
], [
  fixture.alert('NodeClockNotSynchronising', '9m'),
] + [
  fixture.alert('NodeClockNotSynchronising', time, [fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'warning' }, 'Clock not synchronising.', 'Clock at fixture is not synchronising. Ensure NTP is configured on this host.')])
  for time in ['10m', '15m']
] + [
  fixture.alert('NodeClockNotSynchronising', '16m'),
]) +

ruleCase('RAID alerts distinguish failed disks from sustained degradation of the array', [
  ['node_md_disks_required{' + fixture.job('node-exporter') + ',instance="fixture",device="md0"}', '2+0x16'],
  ['node_md_disks{' + fixture.job('node-exporter') + ',instance="fixture",device="md0",state="active"}', '1+0x15 2'],
  ['node_md_disks{' + fixture.job('node-exporter') + ',instance="fixture",device="md0",state="failed"}', '1+0x15 0'],
], [
  fixture.alert('NodeRAIDDiskFailure', '0m', [fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'warning', device: 'md0', state: 'failed' }, 'Failed device in RAID array.', "At least one device in RAID array at fixture failed. Array 'md0' needs attention and possibly a disk swap.")]),
  fixture.alert('NodeRAIDDegraded', '14m'),
  fixture.alert('NodeRAIDDegraded', '15m', [fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'critical', device: 'md0' }, 'RAID Array is degraded.', "RAID array 'md0' at fixture is in degraded state due to one or more disks failures. Number of spare drives is insufficient to fix issue automatically.")]),
  fixture.alert('NodeRAIDDegraded', '16m'),
  fixture.alert('NodeRAIDDiskFailure', '16m'),
]) +

ruleCase('file descriptor warning and critical thresholds fire independently', [
  ['node_filefd_allocated{' + fixture.job('node-exporter') + ',instance="fixture"}', '95+0x15 70'],
  ['node_filefd_maximum{' + fixture.job('node-exporter') + ',instance="fixture"}', '100+0x16'],
  ['node_filefd_allocated{' + fixture.job('node-exporter') + ',instance="elevated"}', '80+0x15 70'],
  ['node_filefd_maximum{' + fixture.job('node-exporter') + ',instance="elevated"}', '100+0x16'],
], [
  fixture.alert('NodeFileDescriptorLimit', '14m'),
  fixture.alert('NodeFileDescriptorLimit', '15m', [
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'warning' }, 'Kernel is predicted to exhaust file descriptors limit soon.', 'File descriptors limit at fixture is currently at 95.00%.'),
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'critical' }, 'Kernel is predicted to exhaust file descriptors limit soon.', 'File descriptors limit at fixture is currently at 95.00%.'),
    fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'elevated', severity: 'warning' }, 'Kernel is predicted to exhaust file descriptors limit soon.', 'File descriptors limit at elevated is currently at 80.00%.'),
  ]),
  fixture.alert('NodeFileDescriptorLimit', '16m'),
]) +

ruleCase('CPU usage excludes idle and iowait and clears when busy time drops', [
  ['node_cpu_seconds_total{' + fixture.job('node-exporter') + ',instance="fixture",cpu="0",mode="user"}', '0+57x17 969'],
  ['node_cpu_seconds_total{' + fixture.job('node-exporter') + ',instance="fixture",cpu="0",mode="idle"}', '0+3x17 111'],
  ['node_cpu_seconds_total{' + fixture.job('node-exporter') + ',instance="iowait",cpu="0",mode="user"}', '0+45x18'],
  ['node_cpu_seconds_total{' + fixture.job('node-exporter') + ',instance="iowait",cpu="0",mode="iowait"}', '0+15x18'],
], [
  fixture.alert('NodeCPUHighUsage', '16m'),
  fixture.alert('NodeCPUHighUsage', '17m', [fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'info' }, 'High CPU usage.', 'CPU usage at fixture has been above 90% for the last 15 minutes, is currently at 95.00%.')]),
  fixture.alert('NodeCPUHighUsage', '18m'),
]) +

ruleCase('load saturation uses load per core in the alert and the dashboard recording rule', [
  ['node_load1{' + fixture.job('node-exporter') + ',instance="fixture"}', '6+0x15 4'],
  ['node_cpu_seconds_total{' + fixture.job('node-exporter') + ',instance="fixture",cpu="0",mode="idle"}', '0+30x16'],
  ['node_cpu_seconds_total{' + fixture.job('node-exporter') + ',instance="fixture",cpu="1",mode="idle"}', '0+30x16'],
], [
  fixture.alert('NodeSystemSaturation', '14m'),
  fixture.alert('NodeSystemSaturation', '15m', [fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'warning' }, 'System saturated, load per core is very high.', 'System load per core at fixture has been above 2 for the last 15 minutes, is currently at 3.00.\nThis might indicate this instance resources saturation and can cause it becoming unresponsive.')]),
  fixture.alert('NodeSystemSaturation', '16m'),
], queries=[
  fixture.query('instance:node_load1_per_cpu:ratio{' + fixture.job('node-exporter') + '}', '15m', [
    ['instance:node_load1_per_cpu:ratio{instance="fixture",' + fixture.job('node-exporter') + '}', 3],
  ]),
]) +

ruleCase('major page faults fire on a sustained rate and clear after counters level off', [
  ['node_vmstat_pgmajfault{' + fixture.job('node-exporter') + ',instance="fixture"}', '0+36000x20 720000+0x4'],
], [
  fixture.alert('NodeMemoryMajorPagesFaults', '19m'),
  fixture.alert('NodeMemoryMajorPagesFaults', '20m', [fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'warning' }, 'Memory major page faults are occurring at very high rate.', 'Memory major pages are occurring at very high rate at fixture, 500 major page faults per second for the last 15 minutes, is currently at 600.00.\nPlease check that there is enough memory available at this instance.')]),
  fixture.alert('NodeMemoryMajorPagesFaults', '25m'),
]) +

ruleCase('low available memory fires after 15 minutes and clears at the threshold', [
  ['node_memory_MemAvailable_bytes{' + fixture.job('node-exporter') + ',instance="fixture"}', '7+0x15 10'],
  ['node_memory_MemTotal_bytes{' + fixture.job('node-exporter') + ',instance="fixture"}', '100+0x16'],
], [
  fixture.alert('NodeMemoryHighUtilization', '14m'),
  fixture.alert('NodeMemoryHighUtilization', '15m', [fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'warning' }, 'Host is running out of memory.', 'Memory is filling up at fixture, has been above 90% for the last 15 minutes, is currently at 93.00%.')]),
  fixture.alert('NodeMemoryHighUtilization', '16m'),
]) +

ruleCase('a sustained disk IO queue fires for the affected device and clears after IO subsides', [
  ['node_disk_io_time_weighted_seconds_total{' + fixture.job('node-exporter') + ',instance="fixture",device="sda"}', '0+720x35 25200+0x4'],
], [
  fixture.alert('NodeDiskIOSaturation', '34m'),
  fixture.alert('NodeDiskIOSaturation', '35m', [fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'warning', device: 'sda' }, 'Disk IO queue is high.', 'Disk IO queue (aqu-sq) is high on sda at fixture, has been above 10 for the last 30 minutes, is currently at 12.00.\nThis symptom might indicate disk saturation.')]),
  fixture.alert('NodeDiskIOSaturation', '40m'),
]) +

ruleCase('systemd reports failed services and independently detects repeated restarts', [
  ['node_systemd_unit_state{' + fixture.job('node-exporter') + ',instance="fixture",name="example.service",state="failed"}', '1+0x5 0+0x16'],
  ['node_systemd_service_restart_total{' + fixture.job('node-exporter') + ',instance="fixture",name="example.service"}', '0+1x18 18+0x4'],
], [
  fixture.alert('NodeSystemdServiceFailed', '4m'),
  fixture.alert('NodeSystemdServiceFailed', '5m', [fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'warning', name: 'example.service', state: 'failed' }, 'Systemd service has entered failed state.', 'Systemd service example.service has entered failed state at fixture')]),
  fixture.alert('NodeSystemdServiceFailed', '6m'),
  fixture.alert('NodeSystemdServiceCrashlooping', '17m'),
  fixture.alert('NodeSystemdServiceCrashlooping', '18m', [fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'warning', name: 'example.service' }, 'Systemd service keeps restaring, possibly crash looping.', 'Systemd service example.service has being restarted too many times at fixture for the last 15 minutes. Please check if service is crash looping.')]),
  fixture.alert('NodeSystemdServiceCrashlooping', '22m'),
]) +

ruleCase('a bonding interface fires when it loses a member and clears when the member returns', [
  ['node_bonding_slaves{' + fixture.job('node-exporter') + ',instance="fixture",master="bond0"}', '2+0x6'],
  ['node_bonding_active{' + fixture.job('node-exporter') + ',instance="fixture",master="bond0"}', '1+0x5 2'],
], [
  fixture.alert('NodeBondingDegraded', '4m'),
  fixture.alert('NodeBondingDegraded', '5m', [fixture.firing({ job: fixture.jobName('node-exporter'), instance: 'fixture', severity: 'warning', master: 'bond0' }, 'Bonding interface is degraded.', 'Bonding interface bond0 on fixture is in degraded state due to one or more slave failures.')]),
  fixture.alert('NodeBondingDegraded', '6m'),
])
