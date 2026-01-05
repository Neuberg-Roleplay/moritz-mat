fx_version 'adamant'
game 'gta5'

author 'Moritz (MAT v4), basierend auf ESX/Leon06/MATv3'
description 'Moritz Admin Tuning (MAT) v4 - Fahrzeugtuning (ESX Legacy)'
lua54 'yes'
version '4.0.0'

shared_script '@es_extended/imports.lua'

server_scripts {
  '@oxmysql/lib/MySQL.lua',
  '@es_extended/locale.lua',
  'de.lua',
  'config.lua',
  'server.lua'
}

client_scripts {
  '@es_extended/locale.lua',
  'de.lua',
  'config.lua',
  'client.lua'
}
