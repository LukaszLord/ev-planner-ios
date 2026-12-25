# EV Planner: skrypt dopisujący do projektu Xcode (App.xcodeproj) pliki ekranu auta (App/CarPlay/*.swift).
# Uruchamiany na Linuksie (gem xcodeproj) po dodaniu nowego pliku; wynik (project.pbxproj) jest w repozytorium.
# Uruchomienie: ruby scripts/dodaj-carplay.rb (z folderu ios/App). Drugie uruchomienie nic nie zmienia.
require 'xcodeproj'

project = Xcodeproj::Project.open('App.xcodeproj')
app = project.targets.find { |t| t.name == 'App' }
parent = project.main_group.find_subpath('App', false)
group = parent.children.find { |c| c.display_name == 'CarPlay' } || parent.new_group('CarPlay', 'CarPlay')

# 1. Pliki źródłowe: grupa w projekcie i kompilacja w aplikacji
Dir.glob('App/CarPlay/*.swift').sort.each do |f|
  name = File.basename(f)
  next if group.files.any? { |x| x.path == name }
  app.add_file_references([group.new_reference(name)])
end

# 2. Plik uprawnień: domyślnie ŻADEN (bez zgody Apple podpis by się nie udał). Budowa, która ma mieć CarPlay, podaje go sama:
#    xcodebuild … EVP_ENTITLEMENTS=App/EVPlannerCarPlay.entitlements (własna nazwa, żeby nie objęło to też widżetów).
ent = 'EVPlannerCarPlay.entitlements'
parent.new_reference(ent) unless parent.files.any? { |x| x.path == ent }
app.build_configurations.each { |c| c.build_settings['CODE_SIGN_ENTITLEMENTS'] = '$(EVP_ENTITLEMENTS)' }

project.save
puts 'Pliki CarPlay są w projekcie.'
