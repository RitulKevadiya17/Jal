-- Areas of the launch city, for the app's "Choose your area" list (free map data has few area names
-- for Surat). Edit in Admin → Settings → App: names separated by commas.
INSERT INTO settings(key, value, label, grp) VALUES
 ('city_areas', '"Adajan, Althan, Amroli, Athwa, Athwalines, Begampura, Bhatar, Bhestan, Bhimrad, Chowk Bazar, City Light, Dabholi, Dindoli, Dumas, Ghod Dod Road, Godadara, Gopipura, Hazira, Ichchhapor, Jahangirabad, Jahangirpura, Katargam, Kosad, Limbayat, Magdalla, Majura Gate, Mota Varachha, Nanavat, Nanpura, Pal, Palanpor, Pandesara, Parle Point, Parvat Patiya, Piplod, Puna, Rander, Rustampura, Sachin, Sagrampura, Salabatpura, Sarthana, Simada, Singanpor, Udhna, Umra, Utran, Varachha, Ved Road, Vesu, Yogi Chowk"', 'Areas of the city (comma separated, shown when customers choose their area)', 'app')
ON CONFLICT (key) DO NOTHING;
