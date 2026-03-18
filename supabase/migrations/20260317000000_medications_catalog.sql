-- ============================================================
-- Medications Catalog
-- Synthetic drug data for autocomplete in prescription UI.
-- Read-only for authenticated users; managed by admin/service role.
-- ============================================================

CREATE TABLE IF NOT EXISTS medications_catalog (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name          TEXT NOT NULL UNIQUE,
  generic_name  TEXT,
  category      TEXT,                        -- e.g. 'Antibiotic', 'Analgesic'
  common_dosages TEXT[],                     -- e.g. ARRAY['250mg','500mg','1g']
  frequency_options TEXT[],                  -- e.g. ARRAY['Once daily','Twice daily','Three times daily']
  is_active     BOOLEAN NOT NULL DEFAULT true,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_medications_catalog_name ON medications_catalog USING gin(to_tsvector('english', name));

-- RLS
ALTER TABLE medications_catalog ENABLE ROW LEVEL SECURITY;

CREATE POLICY "authenticated_read_medications_catalog" ON medications_catalog
  FOR SELECT TO authenticated USING (is_active = true);

CREATE POLICY "service_role_all_medications_catalog" ON medications_catalog
  FOR ALL TO service_role USING (true) WITH CHECK (true);

-- ── Synthetic catalog data ────────────────────────────────
INSERT INTO medications_catalog (name, generic_name, category, common_dosages, frequency_options) VALUES

-- Analgesics / NSAIDs
('Paracetamol', 'Acetaminophen', 'Analgesic', ARRAY['250mg','500mg','650mg','1g'], ARRAY['Once daily','Twice daily','Three times daily','Four times daily','As needed']),
('Ibuprofen', 'Ibuprofen', 'NSAID', ARRAY['200mg','400mg','600mg','800mg'], ARRAY['Twice daily','Three times daily','Four times daily','As needed']),
('Aspirin', 'Acetylsalicylic acid', 'NSAID / Antiplatelet', ARRAY['75mg','150mg','325mg','500mg'], ARRAY['Once daily','Twice daily','Three times daily','As needed']),
('Diclofenac', 'Diclofenac sodium', 'NSAID', ARRAY['25mg','50mg','75mg','100mg'], ARRAY['Twice daily','Three times daily']),
('Naproxen', 'Naproxen', 'NSAID', ARRAY['250mg','500mg'], ARRAY['Twice daily','Three times daily']),
('Tramadol', 'Tramadol hydrochloride', 'Opioid Analgesic', ARRAY['50mg','100mg'], ARRAY['Twice daily','Three times daily','Four times daily','As needed']),
('Codeine', 'Codeine phosphate', 'Opioid Analgesic', ARRAY['15mg','30mg','60mg'], ARRAY['Four times daily','As needed']),
('Celecoxib', 'Celecoxib', 'COX-2 Inhibitor', ARRAY['100mg','200mg'], ARRAY['Once daily','Twice daily']),

-- Antibiotics
('Amoxicillin', 'Amoxicillin', 'Antibiotic - Penicillin', ARRAY['250mg','500mg','875mg'], ARRAY['Twice daily','Three times daily']),
('Amoxicillin + Clavulanate', 'Co-amoxiclav', 'Antibiotic - Penicillin', ARRAY['375mg','625mg','1g'], ARRAY['Twice daily','Three times daily']),
('Azithromycin', 'Azithromycin', 'Antibiotic - Macrolide', ARRAY['250mg','500mg'], ARRAY['Once daily']),
('Clarithromycin', 'Clarithromycin', 'Antibiotic - Macrolide', ARRAY['250mg','500mg'], ARRAY['Twice daily']),
('Ciprofloxacin', 'Ciprofloxacin', 'Antibiotic - Fluoroquinolone', ARRAY['250mg','500mg','750mg'], ARRAY['Twice daily']),
('Levofloxacin', 'Levofloxacin', 'Antibiotic - Fluoroquinolone', ARRAY['250mg','500mg','750mg'], ARRAY['Once daily']),
('Doxycycline', 'Doxycycline hyclate', 'Antibiotic - Tetracycline', ARRAY['50mg','100mg'], ARRAY['Once daily','Twice daily']),
('Metronidazole', 'Metronidazole', 'Antibiotic - Nitroimidazole', ARRAY['200mg','400mg','500mg'], ARRAY['Three times daily','Four times daily']),
('Cephalexin', 'Cefalexin', 'Antibiotic - Cephalosporin', ARRAY['250mg','500mg'], ARRAY['Three times daily','Four times daily']),
('Cefuroxime', 'Cefuroxime axetil', 'Antibiotic - Cephalosporin', ARRAY['250mg','500mg'], ARRAY['Twice daily']),
('Nitrofurantoin', 'Nitrofurantoin', 'Antibiotic - UTI', ARRAY['50mg','100mg'], ARRAY['Four times daily']),
('Trimethoprim', 'Trimethoprim', 'Antibiotic', ARRAY['100mg','200mg'], ARRAY['Twice daily']),
('Clindamycin', 'Clindamycin', 'Antibiotic - Lincosamide', ARRAY['150mg','300mg'], ARRAY['Three times daily','Four times daily']),
('Rifampicin', 'Rifampin', 'Antibiotic - Rifamycin', ARRAY['150mg','300mg','450mg','600mg'], ARRAY['Once daily']),

-- Antifungals / Antivirals
('Fluconazole', 'Fluconazole', 'Antifungal', ARRAY['50mg','150mg','200mg'], ARRAY['Once daily','Once weekly']),
('Clotrimazole', 'Clotrimazole', 'Antifungal - Topical', ARRAY['1% cream','100mg pessary'], ARRAY['Once daily','Twice daily']),
('Acyclovir', 'Acyclovir', 'Antiviral', ARRAY['200mg','400mg','800mg'], ARRAY['Five times daily','Three times daily']),

-- Antihypertensives
('Amlodipine', 'Amlodipine besylate', 'Antihypertensive - CCB', ARRAY['2.5mg','5mg','10mg'], ARRAY['Once daily']),
('Lisinopril', 'Lisinopril', 'Antihypertensive - ACE Inhibitor', ARRAY['2.5mg','5mg','10mg','20mg'], ARRAY['Once daily']),
('Enalapril', 'Enalapril maleate', 'Antihypertensive - ACE Inhibitor', ARRAY['2.5mg','5mg','10mg','20mg'], ARRAY['Once daily','Twice daily']),
('Losartan', 'Losartan potassium', 'Antihypertensive - ARB', ARRAY['25mg','50mg','100mg'], ARRAY['Once daily']),
('Telmisartan', 'Telmisartan', 'Antihypertensive - ARB', ARRAY['20mg','40mg','80mg'], ARRAY['Once daily']),
('Metoprolol', 'Metoprolol succinate', 'Antihypertensive - Beta Blocker', ARRAY['25mg','50mg','100mg'], ARRAY['Once daily','Twice daily']),
('Atenolol', 'Atenolol', 'Antihypertensive - Beta Blocker', ARRAY['25mg','50mg','100mg'], ARRAY['Once daily']),
('Hydrochlorothiazide', 'Hydrochlorothiazide', 'Antihypertensive - Diuretic', ARRAY['12.5mg','25mg'], ARRAY['Once daily']),
('Furosemide', 'Furosemide', 'Diuretic', ARRAY['20mg','40mg','80mg'], ARRAY['Once daily','Twice daily']),
('Spironolactone', 'Spironolactone', 'Diuretic - Aldosterone Antagonist', ARRAY['25mg','50mg','100mg'], ARRAY['Once daily']),

-- Statins / Lipid-lowering
('Atorvastatin', 'Atorvastatin calcium', 'Statin', ARRAY['10mg','20mg','40mg','80mg'], ARRAY['Once daily']),
('Rosuvastatin', 'Rosuvastatin calcium', 'Statin', ARRAY['5mg','10mg','20mg','40mg'], ARRAY['Once daily']),
('Simvastatin', 'Simvastatin', 'Statin', ARRAY['10mg','20mg','40mg'], ARRAY['Once daily']),

-- Antidiabetics
('Metformin', 'Metformin hydrochloride', 'Antidiabetic - Biguanide', ARRAY['500mg','850mg','1000mg'], ARRAY['Twice daily','Three times daily']),
('Glipizide', 'Glipizide', 'Antidiabetic - Sulfonylurea', ARRAY['2.5mg','5mg','10mg'], ARRAY['Once daily','Twice daily']),
('Glimepiride', 'Glimepiride', 'Antidiabetic - Sulfonylurea', ARRAY['1mg','2mg','4mg'], ARRAY['Once daily']),
('Sitagliptin', 'Sitagliptin', 'Antidiabetic - DPP-4 Inhibitor', ARRAY['50mg','100mg'], ARRAY['Once daily']),
('Empagliflozin', 'Empagliflozin', 'Antidiabetic - SGLT2 Inhibitor', ARRAY['10mg','25mg'], ARRAY['Once daily']),
('Insulin Glargine', 'Insulin glargine', 'Antidiabetic - Insulin', ARRAY['10 units','20 units','Custom'], ARRAY['Once daily at bedtime']),
('Insulin Aspart', 'Insulin aspart', 'Antidiabetic - Insulin', ARRAY['Custom dose'], ARRAY['Before meals']),

-- GI / Antacids
('Omeprazole', 'Omeprazole', 'PPI', ARRAY['10mg','20mg','40mg'], ARRAY['Once daily','Twice daily']),
('Pantoprazole', 'Pantoprazole', 'PPI', ARRAY['20mg','40mg'], ARRAY['Once daily','Twice daily']),
('Rabeprazole', 'Rabeprazole sodium', 'PPI', ARRAY['10mg','20mg'], ARRAY['Once daily','Twice daily']),
('Ranitidine', 'Ranitidine', 'H2 Blocker', ARRAY['75mg','150mg','300mg'], ARRAY['Once daily','Twice daily']),
('Domperidone', 'Domperidone', 'Antiemetic / Prokinetic', ARRAY['10mg'], ARRAY['Three times daily','Four times daily']),
('Ondansetron', 'Ondansetron', 'Antiemetic', ARRAY['4mg','8mg'], ARRAY['Twice daily','Three times daily','As needed']),
('Metoclopramide', 'Metoclopramide', 'Antiemetic / Prokinetic', ARRAY['5mg','10mg'], ARRAY['Three times daily']),
('Loperamide', 'Loperamide', 'Antidiarrheal', ARRAY['2mg'], ARRAY['After each loose stool','Twice daily']),
('Bisacodyl', 'Bisacodyl', 'Laxative', ARRAY['5mg','10mg'], ARRAY['Once daily at bedtime']),
('Lactulose', 'Lactulose', 'Laxative - Osmotic', ARRAY['10g/15ml'], ARRAY['Once daily','Twice daily']),

-- Respiratory
('Salbutamol', 'Albuterol', 'Bronchodilator - SABA', ARRAY['100mcg inhaler','2mg','4mg'], ARRAY['As needed','Four times daily']),
('Salmeterol', 'Salmeterol', 'Bronchodilator - LABA', ARRAY['25mcg inhaler','50mcg inhaler'], ARRAY['Twice daily']),
('Montelukast', 'Montelukast sodium', 'Leukotriene Antagonist', ARRAY['4mg','5mg','10mg'], ARRAY['Once daily at bedtime']),
('Beclometasone', 'Beclometasone dipropionate', 'Inhaled Corticosteroid', ARRAY['50mcg','100mcg','200mcg'], ARRAY['Twice daily']),
('Fluticasone', 'Fluticasone propionate', 'Inhaled Corticosteroid', ARRAY['50mcg','100mcg','250mcg'], ARRAY['Twice daily']),
('Ipratropium', 'Ipratropium bromide', 'Anticholinergic Bronchodilator', ARRAY['20mcg inhaler'], ARRAY['Three times daily','Four times daily']),
('Theophylline', 'Theophylline', 'Bronchodilator - Xanthine', ARRAY['100mg','200mg','300mg'], ARRAY['Twice daily']),

-- Antihistamines / Allergy
('Cetirizine', 'Cetirizine hydrochloride', 'Antihistamine', ARRAY['5mg','10mg'], ARRAY['Once daily']),
('Loratadine', 'Loratadine', 'Antihistamine', ARRAY['10mg'], ARRAY['Once daily']),
('Fexofenadine', 'Fexofenadine', 'Antihistamine', ARRAY['60mg','120mg','180mg'], ARRAY['Once daily','Twice daily']),
('Chlorphenamine', 'Chlorpheniramine', 'Antihistamine - Sedating', ARRAY['4mg'], ARRAY['Three times daily','Four times daily']),

-- Corticosteroids
('Prednisolone', 'Prednisolone', 'Corticosteroid', ARRAY['2.5mg','5mg','10mg','20mg','40mg'], ARRAY['Once daily','Twice daily']),
('Dexamethasone', 'Dexamethasone', 'Corticosteroid', ARRAY['0.5mg','1mg','4mg','8mg'], ARRAY['Once daily','Twice daily']),
('Hydrocortisone', 'Hydrocortisone', 'Corticosteroid', ARRAY['10mg','20mg'], ARRAY['Twice daily','Three times daily']),
('Betamethasone', 'Betamethasone', 'Corticosteroid - Topical', ARRAY['0.1% cream','0.025% cream'], ARRAY['Twice daily']),

-- Thyroid
('Levothyroxine', 'Levothyroxine sodium', 'Thyroid Hormone', ARRAY['25mcg','50mcg','75mcg','100mcg','125mcg'], ARRAY['Once daily (morning, fasting)']),
('Carbimazole', 'Carbimazole', 'Antithyroid', ARRAY['5mg','10mg','20mg'], ARRAY['Once daily','Three times daily']),

-- CNS / Neuro / Psych
('Sertraline', 'Sertraline', 'Antidepressant - SSRI', ARRAY['25mg','50mg','100mg'], ARRAY['Once daily']),
('Fluoxetine', 'Fluoxetine', 'Antidepressant - SSRI', ARRAY['10mg','20mg','40mg'], ARRAY['Once daily']),
('Escitalopram', 'Escitalopram', 'Antidepressant - SSRI', ARRAY['5mg','10mg','20mg'], ARRAY['Once daily']),
('Amitriptyline', 'Amitriptyline', 'Antidepressant - TCA', ARRAY['10mg','25mg','50mg','75mg'], ARRAY['Once daily at bedtime']),
('Alprazolam', 'Alprazolam', 'Anxiolytic - Benzodiazepine', ARRAY['0.25mg','0.5mg','1mg'], ARRAY['Twice daily','Three times daily','As needed']),
('Clonazepam', 'Clonazepam', 'Anticonvulsant / Anxiolytic', ARRAY['0.25mg','0.5mg','1mg','2mg'], ARRAY['Once daily','Twice daily']),
('Diazepam', 'Diazepam', 'Anxiolytic - Benzodiazepine', ARRAY['2mg','5mg','10mg'], ARRAY['Twice daily','Three times daily','As needed']),
('Zolpidem', 'Zolpidem', 'Hypnotic', ARRAY['5mg','10mg'], ARRAY['Once daily at bedtime']),
('Phenytoin', 'Phenytoin', 'Anticonvulsant', ARRAY['50mg','100mg'], ARRAY['Twice daily','Three times daily']),
('Carbamazepine', 'Carbamazepine', 'Anticonvulsant / Mood Stabiliser', ARRAY['100mg','200mg','400mg'], ARRAY['Twice daily','Three times daily']),
('Valproate', 'Sodium valproate', 'Anticonvulsant / Mood Stabiliser', ARRAY['200mg','500mg'], ARRAY['Twice daily']),
('Levetiracetam', 'Levetiracetam', 'Anticonvulsant', ARRAY['250mg','500mg','1000mg'], ARRAY['Twice daily']),
('Gabapentin', 'Gabapentin', 'Anticonvulsant / Neuropathic Pain', ARRAY['100mg','300mg','400mg'], ARRAY['Three times daily']),
('Pregabalin', 'Pregabalin', 'Anticonvulsant / Neuropathic Pain', ARRAY['25mg','50mg','75mg','150mg','300mg'], ARRAY['Twice daily','Three times daily']),
('Quetiapine', 'Quetiapine fumarate', 'Antipsychotic', ARRAY['25mg','50mg','100mg','200mg','300mg'], ARRAY['Once daily','Twice daily']),
('Risperidone', 'Risperidone', 'Antipsychotic', ARRAY['0.5mg','1mg','2mg','4mg'], ARRAY['Once daily','Twice daily']),
('Haloperidol', 'Haloperidol', 'Antipsychotic', ARRAY['0.5mg','1.5mg','5mg'], ARRAY['Once daily','Twice daily','Three times daily']),
('Donepezil', 'Donepezil hydrochloride', 'Acetylcholinesterase Inhibitor', ARRAY['5mg','10mg'], ARRAY['Once daily at bedtime']),

-- Anticoagulants / Antiplatelets
('Warfarin', 'Warfarin sodium', 'Anticoagulant', ARRAY['1mg','2mg','3mg','5mg'], ARRAY['Once daily']),
('Rivaroxaban', 'Rivaroxaban', 'Anticoagulant - DOAC', ARRAY['10mg','15mg','20mg'], ARRAY['Once daily']),
('Apixaban', 'Apixaban', 'Anticoagulant - DOAC', ARRAY['2.5mg','5mg'], ARRAY['Twice daily']),
('Clopidogrel', 'Clopidogrel', 'Antiplatelet', ARRAY['75mg'], ARRAY['Once daily']),

-- Vitamins / Supplements
('Vitamin D3', 'Cholecalciferol', 'Vitamin / Supplement', ARRAY['1000 IU','2000 IU','4000 IU','60000 IU'], ARRAY['Once daily','Once weekly','Once monthly']),
('Vitamin B12', 'Cyanocobalamin', 'Vitamin / Supplement', ARRAY['500mcg','1000mcg'], ARRAY['Once daily']),
('Folic Acid', 'Folic acid', 'Vitamin / Supplement', ARRAY['400mcg','1mg','5mg'], ARRAY['Once daily']),
('Ferrous Sulfate', 'Ferrous sulfate', 'Iron Supplement', ARRAY['65mg','200mg'], ARRAY['Once daily','Twice daily']),
('Calcium Carbonate', 'Calcium carbonate', 'Calcium Supplement', ARRAY['500mg','1000mg'], ARRAY['Once daily','Twice daily']),
('Magnesium', 'Magnesium oxide', 'Mineral Supplement', ARRAY['250mg','400mg','500mg'], ARRAY['Once daily']),
('Zinc', 'Zinc sulfate', 'Mineral Supplement', ARRAY['10mg','20mg','50mg'], ARRAY['Once daily']),
('Omega-3', 'Fish oil', 'Supplement', ARRAY['500mg','1000mg'], ARRAY['Once daily','Twice daily']),

-- Urological
('Tamsulosin', 'Tamsulosin hydrochloride', 'Alpha Blocker - BPH', ARRAY['0.4mg'], ARRAY['Once daily']),
('Sildenafil', 'Sildenafil citrate', 'PDE5 Inhibitor', ARRAY['25mg','50mg','100mg'], ARRAY['As needed']),

-- Ophthalmology / ENT
('Timolol Eye Drops', 'Timolol maleate', 'Ophthalmic - Beta Blocker', ARRAY['0.25%','0.5%'], ARRAY['Twice daily']),
('Latanoprost Eye Drops', 'Latanoprost', 'Ophthalmic - Prostaglandin', ARRAY['0.005%'], ARRAY['Once daily at bedtime']),
('Mometasone Nasal Spray', 'Mometasone furoate', 'Nasal Corticosteroid', ARRAY['50mcg/spray'], ARRAY['Once daily']),

-- Hormonal
('Combined Oral Contraceptive', 'Ethinylestradiol + Levonorgestrel', 'Contraceptive', ARRAY['30mcg/150mcg'], ARRAY['Once daily']),
('Progesterone', 'Progesterone', 'Hormone', ARRAY['100mg','200mg','400mg'], ARRAY['Once daily','Twice daily']),

-- Miscellaneous
('Allopurinol', 'Allopurinol', 'Xanthine Oxidase Inhibitor - Gout', ARRAY['100mg','200mg','300mg'], ARRAY['Once daily']),
('Colchicine', 'Colchicine', 'Gout Treatment', ARRAY['0.5mg','1mg'], ARRAY['Twice daily','As needed']),
('Hydroxychloroquine', 'Hydroxychloroquine', 'DMARD / Antimalarial', ARRAY['200mg','400mg'], ARRAY['Once daily','Twice daily']),
('Methotrexate', 'Methotrexate', 'DMARD', ARRAY['2.5mg','10mg','15mg','25mg'], ARRAY['Once weekly']),
('Mesalazine', 'Mesalamine', 'Aminosalicylate - IBD', ARRAY['400mg','800mg'], ARRAY['Three times daily']),
('Ursodeoxycholic Acid', 'Ursodeoxycholic acid', 'Bile Acid', ARRAY['150mg','300mg'], ARRAY['Twice daily','Three times daily']),
('Alendronate', 'Alendronic acid', 'Bisphosphonate', ARRAY['10mg','70mg'], ARRAY['Once daily','Once weekly'])

ON CONFLICT (name) DO NOTHING;
