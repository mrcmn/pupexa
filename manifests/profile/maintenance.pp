# Profile to show a message when the node is in maintenance mode.
#
# Uses the custom fact pupexa_maintenance_mode
# (see lib/facter/pupexa_maintenance_mode.rb).
# Works on Linux and Windows.
class pupexa::profile::maintenance {

  if $facts['pupexa_maintenance_mode'] {
    # notify only prints a message in the agent run output.
    # It does not change anything on the node.
    notify { "${trusted['certname']} is in maintenance mode": }
  }
}
