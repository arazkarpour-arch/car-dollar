class CarConfig {
  final String id;
  final String name;
  final String query; // عبارت جستجو در دیوار
  final String bamaVehicle; // پارامتر خودرو در باما
  final List<String> must; // کلماتی که باید در عنوان باشند
  final List<String> exclude; // کلماتی که نباید باشند
  final int minPrice; // بازه منطقی قیمت (تومان)
  final int maxPrice;

  const CarConfig({
    required this.id,
    required this.name,
    required this.query,
    required this.bamaVehicle,
    required this.must,
    this.exclude = const [],
    required this.minPrice,
    required this.maxPrice,
  });
}

const requestDelay = Duration(seconds: 2);
const maxPages = 2;
const divarCityIds = ['1']; // 1 = تهران

const globalExclude = [
  'قسط', 'اقساط', 'پیش پرداخت', 'حواله', 'اجاره', 'معاوضه', 'لیزینگ', 'ثبت نام'
];

const cars = <CarConfig>[
  CarConfig(
    id: 'peugeot_207_mt',
    name: 'پژو ۲۰۷ دنده‌ای',
    query: 'پژو 207 دنده ای صفر',
    bamaVehicle: 'peugeot,207',
    must: ['207'],
    exclude: ['اتوماتیک', 'پانوراما'],
    minPrice: 500000000,
    maxPrice: 3000000000,
  ),
  CarConfig(
    id: 'saina_s',
    name: 'سایپا ساینا S',
    query: 'ساینا اس صفر',
    bamaVehicle: 'saipa,saina',
    must: ['ساینا'],
    minPrice: 300000000,
    maxPrice: 2000000000,
  ),
  CarConfig(
    id: 'dena_plus_turbo',
    name: 'دنا پلاس توربو',
    query: 'دنا پلاس توربو صفر',
    bamaVehicle: 'ikco,dena',
    must: ['دنا', 'توربو'],
    minPrice: 800000000,
    maxPrice: 4000000000,
  ),
];
