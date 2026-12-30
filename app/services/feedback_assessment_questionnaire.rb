# Source: ziggurat_360_partB_v2-Managers.xlsx, sheet بانک_سوال, rows 6–56.
# Published wording and order are immutable for this version. Each assignment
# also saves a copy of the exact questions applicable to its form type.
module FeedbackAssessmentQuestionnaire
  VERSION = "ziggurat-360-b-v2".freeze
  TYPES = {
    "general" => { label: "همه", description: "رفتارهای عمومی و شایستگی‌های مشترک", audiences: %w[general] },
    "manager" => { label: "مدیران", description: "شایستگی‌های عمومی و رهبری تیم", audiences: %w[general manager] },
    "project_manager" => { label: "مدیر پروژه", description: "شایستگی‌های عمومی، مدیریتی و مدیریت پروژه", audiences: %w[general manager project_manager] }
  }.freeze
  AUDIENCE_LABELS = { "general" => "عمومی", "manager" => "مدیریتی", "project_manager" => "مدیریت پروژه" }.freeze
  RATINGS = {
    "1" => "تقریباً هرگز", "2" => "به‌ندرت", "3" => "گاهی",
    "4" => "اغلب", "5" => "تقریباً همیشه", "na" => "مشاهده نکردم / مرتبط نیست"
  }.freeze
  RELATIONSHIPS = {
    "superior" => "مافوق", "peer" => "همکار", "subordinate" => "زیردست", "self" => "خود"
  }.freeze
  QUESTIONS = [
    { "code" => "K1.1", "competency" => "مسئولیت‌پذیری و پیگیری", "audience" => "general", "text" => "کاری را که می‌پذیرد، تا رسیدن به نتیجه پیگیری می‌کند.", "source" => "C1" }.freeze,
    { "code" => "K1.2", "competency" => "مسئولیت‌پذیری و پیگیری", "audience" => "general", "text" => "اگر مانعی پیش بیاید، پیش از رسیدن مهلت به ذی‌نفعان اطلاع می‌دهد.", "source" => "جدید" }.freeze,
    { "code" => "K1.3", "competency" => "مسئولیت‌پذیری و پیگیری", "audience" => "general", "text" => "نتیجه‌ی کارش را با سند یا گزارش مشخص نشان می‌دهد (نه فقط «انجام شد»).", "source" => "جدید" }.freeze,
    { "code" => "K2.1", "competency" => "انضباط مالی و دقت", "audience" => "general", "text" => "در انجام کار، سقف هزینه و مصوبات را رعایت می‌کند.", "source" => "جدید" }.freeze,
    { "code" => "K2.2", "competency" => "انضباط مالی و دقت", "audience" => "general", "text" => "هزینه یا ریسک پیش‌بینی‌نشده را زود گزارش می‌دهد.", "source" => "جدید" }.freeze,
    { "code" => "K2.3", "competency" => "انضباط مالی و دقت", "audience" => "general", "text" => "اسناد و اطلاعاتی که تهیه می‌کند دقیق است و به‌ندرت نیاز به اصلاح دارد.", "source" => "جدید" }.freeze,
    { "code" => "K3.1", "competency" => "ابتکار و انعطاف در شرایط بحران", "audience" => "general", "text" => "وقتی برنامه‌ی اولیه عملی نیست، راه‌حل جایگزین پیشنهاد می‌دهد.", "source" => "جدید" }.freeze,
    { "code" => "K3.2", "competency" => "ابتکار و انعطاف در شرایط بحران", "audience" => "general", "text" => "با اطلاعات ناقص هم پیشنهاد یا تصمیم روشن ارائه می‌دهد.", "source" => "جدید" }.freeze,
    { "code" => "K3.3", "competency" => "ابتکار و انعطاف در شرایط بحران", "audience" => "general", "text" => "تغییر اولویت‌ها را می‌پذیرد و سریع با آن هماهنگ می‌شود.", "source" => "جدید" }.freeze,
    { "code" => "K4.1", "competency" => "همکاری بین‌واحدی", "audience" => "general", "text" => "اطلاعات لازم را به‌موقع با واحدهای دیگر در میان می‌گذارد.", "source" => "جدید" }.freeze,
    { "code" => "K4.2", "competency" => "همکاری بین‌واحدی", "audience" => "general", "text" => "به درخواست واحدهای دیگر در زمان معقول پاسخ می‌دهد.", "source" => "جدید" }.freeze,
    { "code" => "K4.3", "competency" => "همکاری بین‌واحدی", "audience" => "general", "text" => "به همکاران در انجام کارشان کمک می‌کند و آن‌ها را تشویق می‌کند.", "source" => "C5" }.freeze,
    { "code" => "K4.4", "competency" => "همکاری بین‌واحدی", "audience" => "general", "text" => "در اختلاف نظر کاری، به‌دنبال راه‌حل مشترک است، نه مقصریابی.", "source" => "جدید" }.freeze,
    { "code" => "K5.1", "competency" => "دانش‌سپاری و تداوم کار", "audience" => "general", "text" => "مراحل و اطلاعات کارش را طوری مستند می‌کند که دیگری بتواند ادامه دهد.", "source" => "جدید" }.freeze,
    { "code" => "K5.2", "competency" => "دانش‌سپاری و تداوم کار", "audience" => "general", "text" => "دانش و تجربه‌اش را به همکاران منتقل می‌کند.", "source" => "جدید" }.freeze,
    { "code" => "K5.3", "competency" => "دانش‌سپاری و تداوم کار", "audience" => "general", "text" => "کارش طوری سازمان‌یافته است که در غیاب او کار مهمی متوقف نمی‌ماند.", "source" => "جدید" }.freeze,
    { "code" => "K6.1", "competency" => "رفتار حرفه‌ای و رازداری", "audience" => "general", "text" => "حتی در فشار کاری، با همکاران محترمانه رفتار می‌کند.", "source" => "C2،C4،B4" }.freeze,
    { "code" => "K6.2", "competency" => "رفتار حرفه‌ای و رازداری", "audience" => "general", "text" => "اطلاعات محرمانه‌ی شرکت و همکاران را حفظ می‌کند.", "source" => "C3" }.freeze,
    { "code" => "K6.3", "competency" => "رفتار حرفه‌ای و رازداری", "audience" => "general", "text" => "گفته‌ها و گزارش‌هایش قابل‌اعتماد است و با واقعیت مطابقت دارد.", "source" => "C3" }.freeze,
    { "code" => "K7.1", "competency" => "پایداری و مدیریت فشار کار", "audience" => "general", "text" => "در دوره‌های پرفشار، کارش را اولویت‌بندی می‌کند و منظم پیش می‌برد.", "source" => "جدید" }.freeze,
    { "code" => "K7.2", "competency" => "پایداری و مدیریت فشار کار", "audience" => "general", "text" => "زیر فشار هم واکنش‌هایش مانع همکاری با دیگران نمی‌شود.", "source" => "جدید" }.freeze,
    { "code" => "K7.3", "competency" => "پایداری و مدیریت فشار کار", "audience" => "general", "text" => "وقتی ظرفیتش پر است یا به کمک نیاز دارد، به‌موقع مطرح می‌کند.", "source" => "جدید" }.freeze,
    { "code" => "K8.1", "competency" => "یادگیری و پذیرش بازخورد", "audience" => "general", "text" => "بازخورد را می‌شنود و در کارش اعمال می‌کند.", "source" => "جدید" }.freeze,
    { "code" => "K8.2", "competency" => "یادگیری و پذیرش بازخورد", "audience" => "general", "text" => "از اشتباهات درس می‌گیرد و آن‌ها را تکرار نمی‌کند.", "source" => "جدید" }.freeze,
    { "code" => "K8.3", "competency" => "یادگیری و پذیرش بازخورد", "audience" => "general", "text" => "برای شرایط و ابزارهای جدید کار، مهارت لازم را یاد می‌گیرد.", "source" => "جدید" }.freeze,
    { "code" => "K9.1", "competency" => "ارتباط روشن و صادقانه", "audience" => "general", "text" => "پیام‌ها و درخواست‌هایش روشن و کامل است.", "source" => "جدید" }.freeze,
    { "code" => "K9.2", "competency" => "ارتباط روشن و صادقانه", "audience" => "general", "text" => "هنگام صحبت دیگران دقیق گوش می‌دهد.", "source" => "جدید" }.freeze,
    { "code" => "K9.3", "competency" => "ارتباط روشن و صادقانه", "audience" => "general", "text" => "مشکل یا نظر مخالف را صادقانه و محترمانه مطرح می‌کند.", "source" => "جدید" }.freeze,
    { "code" => "K10.1", "competency" => "فضای اعتماد و توجه به همکاران", "audience" => "general", "text" => "وقتی همکاری نگرانی یا فشار خود را می‌گوید، بدون قضاوت می‌شنود.", "source" => "جدید" }.freeze,
    { "code" => "K10.2", "competency" => "فضای اعتماد و توجه به همکاران", "audience" => "general", "text" => "خبر تأییدنشده و شایعه را در شرکت منتقل نمی‌کند.", "source" => "جدید" }.freeze,
    { "code" => "K10.3", "competency" => "فضای اعتماد و توجه به همکاران", "audience" => "general", "text" => "در گفتگوهای کاری به نظرهای متفاوت فرصت بیان می‌دهد.", "source" => "جدید" }.freeze,
    { "code" => "L1.1", "competency" => "اطلاع‌رسانی شفاف به تیم", "audience" => "manager", "text" => "وضعیت کلی و اولویت‌های جاری را برای تیم روشن توضیح می‌دهد.", "source" => "جدید" }.freeze,
    { "code" => "L1.2", "competency" => "اطلاع‌رسانی شفاف به تیم", "audience" => "manager", "text" => "تغییرات مهم را پیش از آن‌که از منابع غیررسمی شنیده شود، به تیم می‌گوید.", "source" => "جدید" }.freeze,
    { "code" => "L1.3", "competency" => "اطلاع‌رسانی شفاف به تیم", "audience" => "manager", "text" => "به پرسش‌های تیم درباره‌ی وضعیت و آینده صادقانه پاسخ می‌دهد، حتی اگر پاسخ «هنوز نمی‌دانم» باشد.", "source" => "جدید" }.freeze,
    { "code" => "L2.1", "competency" => "حمایت و توسعه تیم", "audience" => "manager", "text" => "کار خوب را به‌طور مشخص تقدیر می‌کند.", "source" => "B3" }.freeze,
    { "code" => "L2.2", "competency" => "حمایت و توسعه تیم", "audience" => "manager", "text" => "بازخورد سازنده را به‌موقع می‌دهد.", "source" => "جدید" }.freeze,
    { "code" => "L2.3", "competency" => "حمایت و توسعه تیم", "audience" => "manager", "text" => "هر وقت لازم باشد در دسترس است و در حل مشکل کاری کمک می‌کند.", "source" => "B2" }.freeze,
    { "code" => "L3.1", "competency" => "تصمیم‌گیری و واگذاری", "audience" => "manager", "text" => "هنگام سپردن کار، انتظار و مهلت را روشن می‌گوید.", "source" => "B6" }.freeze,
    { "code" => "L3.2", "competency" => "تصمیم‌گیری و واگذاری", "audience" => "manager", "text" => "برای انجام کار با تیم مشورت می‌کند و در حیطه‌ی کار آزادی عمل می‌دهد.", "source" => "B1" }.freeze,
    { "code" => "L3.3", "competency" => "تصمیم‌گیری و واگذاری", "audience" => "manager", "text" => "تصمیم‌هایش را بر اساس اطلاعات و شواهد واحد می‌گیرد.", "source" => "B5" }.freeze,
    { "code" => "L4.1", "competency" => "حفظ ظرفیت و جانشین‌پروری", "audience" => "manager", "text" => "بار کار را میان اعضای تیم متعادل و منصفانه تقسیم می‌کند.", "source" => "جدید" }.freeze,
    { "code" => "L4.2", "competency" => "حفظ ظرفیت و جانشین‌پروری", "audience" => "manager", "text" => "به نگرانی‌ها و فشار کاری اعضای تیم توجه نشان می‌دهد.", "source" => "جدید" }.freeze,
    { "code" => "L4.3", "competency" => "حفظ ظرفیت و جانشین‌پروری", "audience" => "manager", "text" => "برای نقش‌های حیاتی تیم، جانشین یا پشتیبان در نظر دارد.", "source" => "جدید" }.freeze,
    { "code" => "L5.1", "competency" => "حمایت از تیم در بحران", "audience" => "manager", "text" => "طوری رفتار می‌کند که اعضای تیم بتوانند نگرانی خود را بدون ترس از پیامد با او مطرح کنند.", "source" => "جدید" }.freeze,
    { "code" => "L5.2", "competency" => "حمایت از تیم در بحران", "audience" => "manager", "text" => "در دوره‌ی فشار، در حد اختیارش بار کار یا برنامه را تنظیم می‌کند.", "source" => "جدید" }.freeze,
    { "code" => "L5.3", "competency" => "حمایت از تیم در بحران", "audience" => "manager", "text" => "در تصمیم‌های مربوط به نیروها (نقش، بار کار، ساعت کار) شفاف و منصفانه عمل می‌کند.", "source" => "جدید" }.freeze,
    { "code" => "L5.4", "competency" => "حمایت از تیم در بحران", "audience" => "manager", "text" => "اگر عضوی نیاز به حمایت داشته باشد، او را محرمانه به منبع مناسب راهنمایی می‌کند.", "source" => "جدید" }.freeze,
    { "code" => "PM.1", "competency" => "مدیریت پروژه", "audience" => "project_manager", "text" => "اهداف، نقاط عطف و مسئول هر کار پروژه را روشن تعریف کرده است.", "source" => "جدید" }.freeze,
    { "code" => "PM.2", "competency" => "مدیریت پروژه", "audience" => "project_manager", "text" => "وضعیت و ریسک‌های پروژه را منظم و صادقانه گزارش می‌دهد.", "source" => "جدید" }.freeze,
    { "code" => "PM.3", "competency" => "مدیریت پروژه", "audience" => "project_manager", "text" => "با واحدهای مرتبط (مالی، فروش، لجستیک) بدون ایجاد بن‌بست هماهنگ می‌کند.", "source" => "جدید" }.freeze,
    { "code" => "PM.4", "competency" => "مدیریت پروژه", "audience" => "project_manager", "text" => "تصمیم‌ها و تعهدات پروژه (قرارداد، پرداخت، تحویل) را مستند می‌کند.", "source" => "جدید" }.freeze,
  ].freeze

  def self.for_type(form_type)
    type = TYPES.fetch(form_type)
    QUESTIONS.select { |question| type[:audiences].include?(question.fetch("audience")) }
  end

  def self.count_for(form_type)
    for_type(form_type).size
  end
end
