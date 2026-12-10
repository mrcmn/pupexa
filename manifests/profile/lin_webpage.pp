# Profile to add custom webserver content
#
# Shows two ways to fill a file:
#   index.html -> content from a template (templates/webpage.html.epp)
#   style.css  -> a static file          (files/style.css)
class pupexa::profile::lin_webpage (
  String $webcontent,
  String $weblocation,
  String $webcss
) {

  file { $weblocation:
    ensure  => file,
    # Render the template. The values in the hash become the template parameters.
    # "== true" turns a missing fact into false.
    content => epp('pupexa/webpage.html.epp', {
      'webcontent'  => $webcontent,
      'maintenance' => $facts['pupexa_maintenance_mode'] == true,
    }),
    require => Class['pupexa::profile::apache'],   # this makes sure the directory is already there on first agent run
  }

  file { $webcss:
    ensure  => file,
    # Copy the file from the files/ directory of this module
    source  => 'puppet:///modules/pupexa/style.css',
    require => Class['pupexa::profile::apache'],
  }
}
