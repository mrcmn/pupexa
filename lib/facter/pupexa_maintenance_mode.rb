# Custom fact: pupexa_maintenance_mode
#
# Returns true if the maintenance file exists (even if it is empty),
# otherwise false.
#
#   Linux / macOS: /etc/pupexa/maintenance
#   Windows:       C:\ProgramData\pupexa\maintenance
Facter.add(:pupexa_maintenance_mode) do
  setcode do
    if Facter.value(:kernel) == 'windows'
      # Ruby also accepts forward slashes in Windows paths.
      File.exist?('C:/ProgramData/pupexa/maintenance')
    else
      File.exist?('/etc/pupexa/maintenance')
    end
  end
end
