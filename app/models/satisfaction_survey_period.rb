require "json"

class SatisfactionSurveyPeriod < ApplicationRecord
  QUESTION_BANK = JSON.parse(<<~'QUESTIONS').map(&:freeze).freeze
[
  {
    "code": "1.1",
    "category": "شفافیت و آینده",
    "question": "درباره‌ی وضعیت و برنامه‌ی شرکت در ماه‌های آینده، اطلاعات کافی و صادقانه دریافت می‌کنم.",
    "kind": "rating"
  },
  {
    "code": "1.2",
    "category": "شفافیت و آینده",
    "question": "نسبت به ادامه‌ی همکاری‌ام با شرکت احساس اطمینان دارم.",
    "kind": "rating"
  },
  {
    "code": "1.3",
    "category": "شفافیت و آینده",
    "question": "به تصمیم‌های مدیریت در این دوره اعتماد دارم.",
    "kind": "rating"
  },
  {
    "code": "2.1",
    "category": "فشار کار و بازیابی",
    "question": "بار کاری‌ام در این دوره قابل‌تحمل بوده است.",
    "kind": "rating"
  },
  {
    "code": "2.2",
    "category": "فشار کار و بازیابی",
    "question": "در ماه‌های اخیر فرصت کافی برای استراحت و بازیابی داشته‌ام.",
    "kind": "rating"
  },
  {
    "code": "2.3",
    "category": "فشار کار و بازیابی",
    "question": "در ماه‌های اخیر توانسته‌ام تمرکزم را روی کار حفظ کنم.",
    "kind": "rating"
  },
  {
    "code": "2.4",
    "category": "فشار کار و بازیابی",
    "question": "بار کار بین همکاران منصفانه تقسیم شده است.",
    "kind": "rating"
  },
  {
    "code": "3.1",
    "category": "حال روحی (بهزیستی)",
    "question": "در ماه‌های اخیر در مجموع روحیه‌ی خوبی داشته‌ام.",
    "kind": "rating"
  },
  {
    "code": "3.2",
    "category": "حال روحی (بهزیستی)",
    "question": "در ماه‌های اخیر بیشتر وقت‌ها احساس آرامش داشته‌ام.",
    "kind": "rating"
  },
  {
    "code": "3.3",
    "category": "حال روحی (بهزیستی)",
    "question": "فشار روانی ناشی از جنگ و شرایط پس از آن را توانسته‌ام مدیریت کنم.",
    "kind": "rating"
  },
  {
    "code": "3.4",
    "category": "حال روحی (بهزیستی)",
    "question": "خواب و انرژی‌ام در ماه‌های اخیر در حد قابل‌قبول بوده است.",
    "kind": "rating"
  },
  {
    "code": "4.1",
    "category": "فشار مالی و عدالت پرداخت",
    "question": "فشار مالی ناشی از شرایط اقتصادی بر زندگی‌ام قابل‌مدیریت است.",
    "kind": "rating"
  },
  {
    "code": "4.2",
    "category": "فشار مالی و عدالت پرداخت",
    "question": "با توجه به شرایط فعلی، حقوق و مزایای شرکت را منصفانه می‌دانم.",
    "kind": "rating"
  },
  {
    "code": "5.1",
    "category": "حمایت و فضای امن",
    "question": "می‌توانم نگرانی‌هایم را بدون ترس از پیامد با مدیر مستقیمم مطرح کنم.",
    "kind": "rating"
  },
  {
    "code": "5.2",
    "category": "حمایت و فضای امن",
    "question": "مدیر مستقیمم در این دوره پشتیبان من بوده است.",
    "kind": "rating"
  },
  {
    "code": "5.3",
    "category": "حمایت و فضای امن",
    "question": "از اقدامات شرکت برای حمایت از کارکنان در این دوره آگاهم و آن‌ها را مفید می‌دانم.",
    "kind": "rating"
  },
  {
    "code": "5.4",
    "category": "حمایت و فضای امن",
    "question": "اگر به حمایت روانی یا مشاوره و گفتگو نیاز داشته باشم، می‌دانم از کجا بگیرم و با چه کسی صحبت کنم.",
    "kind": "rating"
  },
  {
    "code": "6.1",
    "category": "تعلق و معنا",
    "question": "به همکارانم و شرکت احساس تعلق دارم.",
    "kind": "rating"
  },
  {
    "code": "6.2",
    "category": "تعلق و معنا",
    "question": "اگر شرایط مشابه ادامه یابد، همچنان مایلم در شرکت بمانم.",
    "kind": "rating"
  },
  {
    "code": "6.3",
    "category": "تعلق و معنا",
    "question": "کارم در این دوره برایم معنادار و ارزشمند بوده است.",
    "kind": "rating"
  },
  {
    "code": "text1",
    "category": "پرسش‌های باز",
    "question": "مهم‌ترین چیزی که شرکت می‌تواند در ۳ ماه آینده برای کمک به تو انجام دهد چیست؟",
    "kind": "text"
  },
  {
    "code": "text2",
    "category": "پرسش‌های باز",
    "question": "در این دوره چه چیزی بیش از همه برایت کمک‌کننده بوده است؟",
    "kind": "text"
  }
]
  QUESTIONS

  has_many :responses, class_name: "SatisfactionSurveyResponse", dependent: :restrict_with_exception
  belongs_to :activated_by, class_name: "User", optional: true
  attr_readonly :year, :half, :questions
  scope :active, -> { where(active_slot: 1) }
  validates :year, inclusion: { in: 1300..1600 }
  validates :half, inclusion: { in: [1, 2] }
  validates :year, uniqueness: { scope: :half }
  validates :active_slot, inclusion: { in: [1, nil] }
  validates :active_slot, uniqueness: true, allow_nil: true
  validates :questions, presence: true

  def active?
    active_slot == 1
  end

  def label
    "#{year} | #{half == 1 ? 'First Half' : 'Second Half'}"
  end
end
