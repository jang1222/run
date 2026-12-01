// Supabase 연결 정보 — Supabase 대시보드 → Project Settings → API Keys 에서 복사.
// supabaseAnonKey 에는 "anon public" (또는 "publishable") 키만 넣습니다. 이 키는 공개되어도 되는 키이며,
// 데이터 보호는 supabase/schema.sql 의 행 단위 보안(RLS)이 담당합니다.
// service_role / secret 키는 절대 넣지 마세요.
window.PLANNER_CONFIG = {
  supabaseUrl: "https://pabmxkhbqqxbqqhdfxbv.supabase.co",
  supabaseAnonKey: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InBhYm14a2hicXF4YnFxaGRmeGJ2Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTYxMDIxODcsImV4cCI6MjExMTY3ODE4N30.-fojCk7ASHSRlQcD77aQsYPn_RV7TyPaWbR4BvGyg70"
};
