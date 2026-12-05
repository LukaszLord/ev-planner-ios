# EV Planner: jednorazowy skrypt dopisujący do projektu Xcode (App.xcodeproj) rozszerzenie z widżetami
# EVPlannerWidgets (WidgetKit) i osadzający je w aplikacji. Uruchamiany przez Claude na Linuksie
# (gem xcodeproj), wynik (project.pbxproj) jest w repozytorium – na Macu w chmurze nic się już nie generuje.
# Uruchomienie: ruby scripts/dodaj-widzety.rb (z folderu ios/App). Drugie uruchomienie nic nie zmienia.
require 'xcodeproj'

project = Xcodeproj::Project.open('App.xcodeproj')
if project.targets.any? { |t| t.name == 'EVPlannerWidgets' }
  puts 'Widżety już są w projekcie – nic do zrobienia.'
  exit 0
end
app = project.targets.find { |t| t.name == 'App' }

# 1. Nowy cel: rozszerzenie aplikacji (widżety wymagają iOS 17 przez konfigurację AppIntent)
ext = project.new_target(:app_extension, 'EVPlannerWidgets', :ios, '17.0')

# 2. Pliki źródłowe widżetów (folder EVPlannerWidgets/) – grupa w projekcie i faza kompilacji
group = project.main_group.new_group('EVPlannerWidgets', 'EVPlannerWidgets')
Dir.glob('EVPlannerWidgets/*.swift').sort.each do |f|
  ref = group.new_reference(File.basename(f))
  ext.add_file_references([ref])
end
group.new_reference('Info.plist') # tylko widoczny w projekcie, nie kompilowany

# 3. Ustawienia budowania rozszerzenia (Debug i Release)
ext.build_configurations.each do |c|
  s = c.build_settings
  s['INFOPLIST_FILE'] = 'EVPlannerWidgets/Info.plist'
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'pl.evplanner.app.EVPlannerWidgets'
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['SWIFT_VERSION'] = '5.0'
  s['TARGETED_DEVICE_FAMILY'] = '1'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '17.0'
  s['SKIP_INSTALL'] = 'YES'
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['MARKETING_VERSION'] = '1.0'
  s['CURRENT_PROJECT_VERSION'] = '1'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
end

# 4. Aplikacja zależy od rozszerzenia i kopiuje je do App.app/PlugIns ("Embed Foundation Extensions")
app.add_dependency(ext)
embed = app.new_copy_files_build_phase('Embed Foundation Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
bf = embed.add_file_reference(ext.product_reference)
bf.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }

project.save
puts 'Dodano cel EVPlannerWidgets i osadzono go w aplikacji.'
