import 'package:flutter/material.dart';
import '../../app/theme/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/drills_repository.dart';
import '../../models/drill.dart';
import '../../shared/widgets/custom_card.dart';
import 'drill_detail_screen.dart';

class DrillsLibraryScreen extends StatefulWidget {
  const DrillsLibraryScreen({super.key});

  @override
  State<DrillsLibraryScreen> createState() => _DrillsLibraryScreenState();
}

class _DrillsLibraryScreenState extends State<DrillsLibraryScreen> {
  String _selectedAttribute = 'All';
  String _selectedDifficulty = 'All';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  final List<String> _attributes = [
    'All',
    AppConstants.speed,
    AppConstants.agility,
    AppConstants.reaction,
    AppConstants.endurance,
    AppConstants.balance,
  ];

  final List<String> _difficulties = [
    'All',
    'Beginner',
    'Intermediate',
    'Advanced',
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Drill> get _filteredDrills {
    return DrillsRepository.allDrills.where((drill) {
      final matchesAttribute = _selectedAttribute == 'All' ||
          drill.categoryAttribute.toLowerCase() == _selectedAttribute.toLowerCase();

      final matchesDifficulty = _selectedDifficulty == 'All' ||
          drill.difficulty.toLowerCase() == _selectedDifficulty.toLowerCase();

      final matchesSearch = _searchQuery.isEmpty ||
          drill.title.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          drill.description.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          drill.targetMetric.toLowerCase().contains(_searchQuery.toLowerCase());

      return matchesAttribute && matchesDifficulty && matchesSearch;
    }).toList();
  }

  Color _getAttributeColor(String attr) {
    switch (attr.toLowerCase()) {
      case 'speed':
        return AppColors.primary;
      case 'agility':
        return AppColors.secondary;
      case 'reaction':
        return AppColors.accentGold;
      case 'endurance':
        return AppColors.indigo;
      case 'balance':
        return const Color(0xFFEC4899);
      default:
        return AppColors.primary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final filteredList = _filteredDrills;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Drills Library'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Top Controls Section
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Search Bar
                  TextField(
                    controller: _searchController,
                    onChanged: (val) {
                      setState(() {
                        _searchQuery = val.trim();
                      });
                    },
                    style: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Search drills by name or metric...',
                      hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 14),
                      prefixIcon: const Icon(Icons.search_rounded, color: AppColors.textMuted),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, color: AppColors.textMuted),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _searchQuery = '';
                                });
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: AppColors.surface,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.surfaceLight),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.surfaceLight),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.primary),
                      ),
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Attribute Filter Chips
                  SizedBox(
                    height: 38,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: _attributes.length,
                      itemBuilder: (context, index) {
                        final attr = _attributes[index];
                        final isSelected = attr == _selectedAttribute;

                        return Padding(
                          padding: const EdgeInsets.only(right: 8.0),
                          child: FilterChip(
                            selected: isSelected,
                            label: Text(attr),
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: isSelected ? Colors.black : AppColors.textSecondary,
                            ),
                            selectedColor: AppColors.primary,
                            backgroundColor: AppColors.surface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                              side: BorderSide(
                                color: isSelected ? AppColors.primary : AppColors.surfaceLight,
                              ),
                            ),
                            onSelected: (_) {
                              setState(() {
                                _selectedAttribute = attr;
                              });
                            },
                          ),
                        );
                      },
                    ),
                  ),

                  const SizedBox(height: 10),

                  // Difficulty Filter Pills & Count
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: _difficulties.map((diff) {
                          final isSelected = diff == _selectedDifficulty;
                          return GestureDetector(
                            onTap: () => setState(() => _selectedDifficulty = diff),
                            child: Container(
                              margin: const EdgeInsets.only(right: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? AppColors.secondary.withValues(alpha: 0.2)
                                    : AppColors.surface,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: isSelected ? AppColors.secondary : AppColors.surfaceLight,
                                ),
                              ),
                              child: Text(
                                diff,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: isSelected ? AppColors.secondary : AppColors.textMuted,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),

                      Text(
                        '${filteredList.length} Drills',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const Divider(height: 16, color: AppColors.surfaceLight),

            // Drills List / Empty State
            Expanded(
              child: filteredList.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.search_off_rounded, size: 56, color: AppColors.textMuted),
                          const SizedBox(height: 14),
                          const Text(
                            'No drills matched your filters',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Try adjusting your search query or attribute filters.',
                            style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(20.0),
                      itemCount: filteredList.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 14),
                      itemBuilder: (context, index) {
                        final drill = filteredList[index];
                        final attrColor = _getAttributeColor(drill.categoryAttribute);

                        return CustomCard(
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => DrillDetailScreen(drill: drill),
                              ),
                            );
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: attrColor.withValues(alpha: 0.2),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: attrColor),
                                        ),
                                        child: Text(
                                          drill.categoryAttribute.toUpperCase(),
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: attrColor,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: AppColors.surfaceLight,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          drill.difficulty,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const Icon(
                                    Icons.arrow_forward_ios_rounded,
                                    size: 14,
                                    color: AppColors.textMuted,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                drill.title,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                drill.description,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                  height: 1.3,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  const Icon(Icons.repeat_rounded, size: 14, color: AppColors.primary),
                                  const SizedBox(width: 4),
                                  Text(
                                    drill.recommendedSetsReps,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  const Spacer(),
                                  const Icon(Icons.fitness_center_rounded, size: 14, color: AppColors.textMuted),
                                  const SizedBox(width: 4),
                                  Text(
                                    drill.equipment,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
