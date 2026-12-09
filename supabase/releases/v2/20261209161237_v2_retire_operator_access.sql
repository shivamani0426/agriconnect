-- Retire the unused platform-operator workflow while retaining archived records.
revoke execute on function
 public.v2_is_operator(), private.v2_is_operator(),
 public.v2_report_listing(uuid,text), private.v2_report_listing(uuid,text),
 public.v2_operator_overview(), private.v2_operator_overview(),
 public.v2_operator_decide(uuid,boolean,text), private.v2_operator_decide(uuid,boolean,text),
 public.v2_operator_release(uuid,text), private.v2_operator_release(uuid,text)
from public, anon, authenticated, service_role;

notify pgrst, 'reload schema';
