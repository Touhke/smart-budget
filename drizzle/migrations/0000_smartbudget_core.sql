CREATE TABLE public.user_settings (
  user_id uuid PRIMARY KEY DEFAULT auth.uid(),
  opening_balance integer NOT NULL DEFAULT 0 CHECK (opening_balance >= 0),
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.user_settings TO authenticated;
GRANT ALL ON public.user_settings TO service_role;
ALTER TABLE public.user_settings ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Own settings" ON public.user_settings FOR ALL TO authenticated
  USING (user_id = (select auth.uid())) WITH CHECK (user_id = (select auth.uid()));

CREATE TABLE public.categories (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL DEFAULT auth.uid(),
  name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 60),
  icon text NOT NULL DEFAULT 'tag',
  kind text NOT NULL DEFAULT 'expense' CHECK (kind IN ('expense','income')),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX categories_user_idx ON public.categories (user_id, created_at);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.categories TO authenticated;
GRANT ALL ON public.categories TO service_role;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Own categories" ON public.categories FOR ALL TO authenticated
  USING (user_id = (select auth.uid())) WITH CHECK (user_id = (select auth.uid()));

CREATE TABLE public.savings_goals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL DEFAULT auth.uid(),
  name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 80),
  target_amount integer NOT NULL CHECK (target_amount > 0),
  target_date date,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX savings_goals_user_idx ON public.savings_goals (user_id, created_at);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.savings_goals TO authenticated;
GRANT ALL ON public.savings_goals TO service_role;
ALTER TABLE public.savings_goals ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Own goals" ON public.savings_goals FOR ALL TO authenticated
  USING (user_id = (select auth.uid())) WITH CHECK (user_id = (select auth.uid()));

CREATE TABLE public.transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL DEFAULT auth.uid(),
  type text NOT NULL CHECK (type IN ('income','expense','savings_deposit','savings_withdrawal')),
  amount integer NOT NULL CHECK (amount > 0),
  occurred_on date NOT NULL DEFAULT CURRENT_DATE,
  category_id uuid REFERENCES public.categories(id) ON DELETE RESTRICT,
  goal_id uuid REFERENCES public.savings_goals(id) ON DELETE CASCADE,
  description text NOT NULL DEFAULT '' CHECK (char_length(description) <= 200),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK ((type IN ('income','expense') AND goal_id IS NULL) OR (type IN ('savings_deposit','savings_withdrawal') AND goal_id IS NOT NULL AND category_id IS NULL))
);
CREATE INDEX transactions_user_date_idx ON public.transactions (user_id, occurred_on DESC, created_at DESC);
CREATE INDEX transactions_category_idx ON public.transactions (category_id);
CREATE INDEX transactions_goal_idx ON public.transactions (goal_id);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.transactions TO authenticated;
GRANT ALL ON public.transactions TO service_role;
ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Own transactions" ON public.transactions FOR ALL TO authenticated
  USING (user_id = (select auth.uid())) WITH CHECK (user_id = (select auth.uid()));

CREATE TABLE public.budgets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL DEFAULT auth.uid(),
  category_id uuid NOT NULL REFERENCES public.categories(id) ON DELETE CASCADE,
  month date NOT NULL,
  limit_amount integer NOT NULL CHECK (limit_amount > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, category_id, month)
);
CREATE INDEX budgets_user_month_idx ON public.budgets (user_id, month);
CREATE INDEX budgets_category_idx ON public.budgets (category_id);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.budgets TO authenticated;
GRANT ALL ON public.budgets TO service_role;
ALTER TABLE public.budgets ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Own budgets" ON public.budgets FOR ALL TO authenticated
  USING (user_id = (select auth.uid())) WITH CHECK (user_id = (select auth.uid()));

CREATE TABLE public.assistant_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL DEFAULT auth.uid(),
  conversation_id uuid NOT NULL,
  role text NOT NULL CHECK (role IN ('user','assistant')),
  content text NOT NULL,
  link text,
  period text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX assistant_messages_user_idx ON public.assistant_messages (user_id, created_at DESC);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.assistant_messages TO authenticated;
GRANT ALL ON public.assistant_messages TO service_role;
ALTER TABLE public.assistant_messages ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Own assistant messages" ON public.assistant_messages FOR ALL TO authenticated
  USING (user_id = (select auth.uid())) WITH CHECK (user_id = (select auth.uid()));

CREATE TABLE public.smart_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL DEFAULT auth.uid(),
  month date NOT NULL,
  content jsonb NOT NULL,
  fingerprint text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, month)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.smart_reports TO authenticated;
GRANT ALL ON public.smart_reports TO service_role;
ALTER TABLE public.smart_reports ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Own smart reports" ON public.smart_reports FOR ALL TO authenticated
  USING (user_id = (select auth.uid())) WITH CHECK (user_id = (select auth.uid()));

CREATE TABLE public.ai_usage (
  user_id uuid NOT NULL,
  day date NOT NULL,
  calls integer NOT NULL DEFAULT 0,
  PRIMARY KEY (user_id, day)
);
GRANT SELECT ON public.ai_usage TO authenticated;
GRANT ALL ON public.ai_usage TO service_role;
ALTER TABLE public.ai_usage ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Read own AI usage" ON public.ai_usage FOR SELECT TO authenticated
  USING (user_id = (select auth.uid()));

CREATE FUNCTION public.bump_ai_usage(daily_limit integer)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  uid uuid := auth.uid();
  used integer;
BEGIN
  IF uid IS NULL THEN
    RETURN false;
  END IF;
  INSERT INTO public.ai_usage (user_id, day, calls)
  VALUES (uid, (now() AT TIME ZONE 'utc')::date, 1)
  ON CONFLICT (user_id, day) DO UPDATE SET calls = public.ai_usage.calls + 1
  RETURNING calls INTO used;
  RETURN used <= daily_limit;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.bump_ai_usage(integer) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.bump_ai_usage(integer) TO authenticated, service_role;