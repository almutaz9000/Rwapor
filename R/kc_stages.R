#' Days reserved for the crop-development stage when stage lengths are scaled
#'
#' When a season is shorter than the sum of the standard initial, mid and late
#' stage lengths, the stages are scaled by `total_days / (fixed_sum + reserve)`.
#' The reserve keeps roughly this many days free so the rounded stages do not
#' consume the whole season and leave the development stage empty.
#' @keywords internal
#' @noRd
.WAPOR_KC_DEV_RESERVE_DAYS <- 10L

#' Resolve FAO-56 Kc stage lengths for a season of `total_days`
#'
#' Single source of truth for the proportional stage scaling previously
#' duplicated in `wapor_build_kc_by_class()`, the analysis registry, the tiled
#' processing kernel and `kc_adjust`. The caller keeps responsibility for any
#' "season shorter than standard stages" warning (each has its own once-only
#' cache).
#'
#' @param total_days Season length in days.
#' @param l_ini_days,l_mid_days,l_late_days Standard stage lengths in days.
#' @return List with integer `l_ini`, `l_dev`, `l_mid`, `l_late` and logical
#'   `scaled` (TRUE when the season was shorter than the standard stages).
#' @keywords internal
#' @noRd
.wapor_kc_stage_lengths <- function(total_days, l_ini_days, l_mid_days, l_late_days) {
  fixed_sum <- l_ini_days + l_mid_days + l_late_days
  if (total_days >= fixed_sum) {
    return(list(
      l_ini = as.integer(l_ini_days),
      l_dev = as.integer(total_days - fixed_sum),
      l_mid = as.integer(l_mid_days),
      l_late = as.integer(l_late_days),
      scaled = FALSE
    ))
  }

  scale_factor <- total_days / (fixed_sum + .WAPOR_KC_DEV_RESERVE_DAYS)
  l_ini <- max(1L, as.integer(round(l_ini_days * scale_factor)))
  l_mid <- max(1L, as.integer(round(l_mid_days * scale_factor)))
  l_late <- max(1L, as.integer(round(l_late_days * scale_factor)))
  if (l_ini + l_mid + l_late > total_days) {
    # Rounding (or the max(1L, .) floors) overshot the season: fall back to a
    # strictly proportional split and leave no development stage.
    l_ini <- max(1L, as.integer(floor(total_days * (l_ini_days / fixed_sum))))
    l_mid <- max(1L, as.integer(floor(total_days * (l_mid_days / fixed_sum))))
    l_late <- max(0L, as.integer(total_days - l_ini - l_mid))
    l_dev <- 0L
  } else {
    l_dev <- as.integer(total_days - (l_ini + l_mid + l_late))
  }
  list(l_ini = l_ini, l_dev = l_dev, l_mid = l_mid, l_late = l_late, scaled = TRUE)
}
