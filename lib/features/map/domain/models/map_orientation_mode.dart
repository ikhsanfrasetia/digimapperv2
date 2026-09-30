enum MapOrientationMode {
  northUp,
  follow,
  courseUp,
  compass,
  freeRotate;

  String get label {
    switch (this) {
      case MapOrientationMode.northUp:
        return 'North Up';
      case MapOrientationMode.follow:
        return 'Follow Me';
      case MapOrientationMode.courseUp:
        return 'Course Up';
      case MapOrientationMode.compass:
        return 'Compass';
      case MapOrientationMode.freeRotate:
        return 'Free Rotate';
    }
  }

  String get description {
    switch (this) {
      case MapOrientationMode.northUp:
        return 'Map is locked North-Up (0°)';
      case MapOrientationMode.follow:
        return 'Map follows current position (North-Up)';
      case MapOrientationMode.courseUp:
        return 'Map rotates with movement direction (GPS Course)';
      case MapOrientationMode.compass:
        return 'Map rotates with device magnetic compass';
      case MapOrientationMode.freeRotate:
        return 'Map rotation is manually controlled';
    }
  }
}
