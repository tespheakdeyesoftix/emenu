ALTER TABLE employee ADD COLUMN basic_salary_currency TEXT
  CHECK (basic_salary_currency IN ('USD', 'KHR'));
