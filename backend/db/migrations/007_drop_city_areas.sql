-- The typed list of city areas is not used: areas come from the map service, from what customers
-- nearby chose and from the areas partners serve.
DELETE FROM settings WHERE key = 'city_areas';
