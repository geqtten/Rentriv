import 'package:flutter_bloc/flutter_bloc.dart';

EventTransformer<T> sequential<T>() =>
    (events, mapper) => events.asyncExpand(mapper);
